import Foundation

/// The span the analyzer sweeps: its start and stop frequencies in hertz (and its sweep points, when read from it).
public struct SweepRange: Equatable, Codable, Sendable {
  public var start: Int64
  public var stop: Int64
  public var points: Int?

  public init(start: Int64, stop: Int64, points: Int? = nil) {
    self.start = start
    self.stop = stop
    self.points = points
  }

  /// The reply to `sweep`: "902000000 928000000 450" (start, stop, points).
  public init?(reply: String) {
    let numbers = reply.split(whereSeparator: { $0 == " " || $0.isNewline }).compactMap { Int64($0) }
    guard numbers.count >= 2, numbers[0] <= numbers[1] else { return nil }
    self.init(start: numbers[0], stop: numbers[1], points: numbers.count > 2 ? Int(numbers[2]) : nil)
  }

  /// "902–928 MHz", "2400–2483.5 MHz", "87.5–108 MHz".
  public var label: String { Frequency.range(start, stop) }

  /// Whether two spans are the same to within a hertz per megahertz: near enough for a band's checkmark, or for a span
  /// the analyzer brought into its range. Not for whether to send one (`isSet`): at 2.4 GHz that's 2.4 kHz at each end,
  /// about half of a span 10 kHz wide.
  public func matches(_ other: SweepRange) -> Bool {
    let tolerance = max(1, max(stop, other.stop) / 1_000_000)
    return abs(start - other.start) <= tolerance && abs(stop - other.stop) <= tolerance
  }

  /// Whether the analyzer has this span when it says `current`. The firmware keeps a start and a stop to the hertz, and
  /// a span too narrow for its points as zero span at the middle, brought to an even hertz (`set_sweep_frequency` in
  /// main.c, the same in v1.4-333 and v1.4-345): such a span set from a wide one is told by that when it's asked for
  /// again. Set from one as narrow, it may come out elsewhere, as the firmware does this after the start and again
  /// after the stop: 3 Hz asked for at zero span read back as its stop at both ends, and asked for again as its last
  /// hertz (tinySA Ultra+ ZS406, v1.4-345). It isn't taken for set then, and is sent again.
  public func isSet(on current: SweepRange) -> Bool {
    if (start, stop) == (current.start, current.stop) { return true }  // a band of MULTI BAND's can be a few hertz wide
    let half = (stop - start) / 2
    guard half > 0, half < Int64((current.points ?? 450) / 2) else { return false }
    let middle = (start + stop) / 2
    let kept = middle + middle % 2
    return (kept, kept) == (current.start, current.stop)
  }

  /// The commands that take the analyzer from `current` to this span. Start and stop go one at a time, in the order
  /// that never makes start pass stop: the analyzer would take the moment they meet for a zero span and reset its
  /// sweep time. None when it has this span already (`isSet`): a start sent again starts every trace over.
  public func commands(from current: SweepRange?) -> [String] {
    if let current, isSet(on: current) { return [] }
    let startFirst = current.map { self.start < $0.stop } ?? true
    let setStart = "sweep start \(self.start)"
    let setStop = "sweep stop \(self.stop)"
    return startFirst ? [setStart, setStop] : [setStop, setStart]
  }
}

/// Frequencies as people write them.
public enum Frequency {
  /// Hertz from "902M", "2.4G", "433.92 MHz", "100k", "915000000", "1.2e9"; nil if it isn't one.
  public static func parse(_ text: String) -> Int64? {
    var body = text.trimmingCharacters(in: .whitespaces).lowercased()
    if body.hasSuffix("hz") { body.removeLast(2) }
    body = body.trimmingCharacters(in: .whitespaces)
    var factor = 1.0
    if let last = body.last, let multiple = ["k": 1e3, "m": 1e6, "g": 1e9][String(last)] {
      factor = multiple
      body.removeLast()
    }
    guard let value = Double(body.trimmingCharacters(in: .whitespaces)), value.isFinite, value >= 0 else { return nil }
    let hertz = (value * factor).rounded()
    guard hertz < 1e12 else { return nil }
    return Int64(hertz)
  }

  /// A frequency typed in a box, where a number alone is read as people type one: under 10 in gigahertz ("2.4" is
  /// 2.4 GHz), from 10 in megahertz ("915" is 915 MHz), from 100,000 in hertz ("915000000"). With a unit ("100 kHz",
  /// "433.92M", "2.4 GHz", "915000000 Hz") as it says; kilohertz only when written. Nil if it isn't one.
  public static func parseTyped(_ text: String) -> Int64? {
    let body = text.trimmingCharacters(in: .whitespaces)
    guard let value = Double(body), value.isFinite else { return parse(text) }
    guard value >= 0 else { return nil }
    let factor = value < 10 ? 1e9 : value < 100_000 ? 1e6 : 1
    let hertz = (value * factor).rounded()
    guard hertz < 1e12 else { return nil }
    return Int64(hertz)
  }

  /// "902 MHz", "2483.5 MHz", "100 kHz": megahertz from 1 MHz up (as bands are written, below 10 GHz), without trailing
  /// zeros.
  public static func format(_ hertz: Int64) -> String {
    let (value, unit) = scaled(hertz, unit(for: hertz))
    return "\(value) \(unit)"
  }

  /// "100 kHz", "960 MHz", "6 GHz", "7.3 GHz": gigahertz from 1 GHz up, for an analyzer's range.
  public static func short(_ hertz: Int64) -> String {
    let unit = hertz >= 1_000_000_000 ? "GHz" : hertz >= 1_000_000 ? "MHz" : hertz >= 1_000 ? "kHz" : "Hz"
    let (value, _) = scaled(hertz, unit)
    return "\(value) \(unit)"
  }

  /// "902–928 MHz": one unit for both ends, the stop's.
  public static func range(_ start: Int64, _ stop: Int64) -> String {
    let unit = unit(for: stop)
    return "\(scaled(start, unit).value)–\(scaled(stop, unit).value) \(unit)"
  }

  private static func unit(for hertz: Int64) -> String {
    hertz >= 10_000_000_000 ? "GHz" : hertz >= 1_000_000 ? "MHz" : hertz >= 1_000 ? "kHz" : "Hz"
  }

  private static func scaled(_ hertz: Int64, _ unit: String) -> (value: String, unit: String) {
    let divisor: Double = ["GHz": 1e9, "MHz": 1e6, "kHz": 1e3][unit] ?? 1
    var text = String(format: "%.6f", Double(hertz) / divisor)
    while text.hasSuffix("0") { text.removeLast() }
    if text.hasSuffix(".") { text.removeLast() }
    return (text, unit)
  }
}

/// A band to sweep in one click: a name and its span.
public struct BandPreset: Equatable, Codable, Sendable, Identifiable {
  public var name: String
  public var range: SweepRange
  public var id: String { name }

  public init(name: String, start: Int64, stop: Int64) {
    self.name = name
    range = SweepRange(start: start, stop: stop)
  }

  /// The band of `bands` the analyzer sweeps now, if its start and stop are one's: the Band menu's checkmark, however
  /// the span was set (a band chosen, Custom Span, the tinySA's own keypad, a program).
  ///
  /// `said` is the span the analyzer itself gave (`sweep`): a band matches it to within a hertz per megahertz
  /// (`SweepRange.matches`), and of several narrow ones that do, the nearest. `onScreen` is the span the screen's
  /// labels show, which are rounded more: a band matches it to within three of the sweep's points (`onScreenSlack`), and
  /// of several that do, the nearest. The labels are the newer of the two (a span typed on the tinySA shows there at
  /// once), so where both are known and disagree the labels count, and where they agree the analyzer's own does, being
  /// exact. With neither known, or zero span, no band is the current one.
  public static func current(of bands: [BandPreset], said: SweepRange?, onScreen: SweepRange?) -> BandPreset? {
    func near(_ a: SweepRange, _ b: SweepRange) -> Bool {
      let slack = onScreenSlack(b)
      return abs(a.start - b.start) <= slack && abs(a.stop - b.stop) <= slack
    }
    func nearest(_ bands: [BandPreset], to span: SweepRange) -> BandPreset? {
      bands.min {
        abs($0.range.start - span.start) + abs($0.range.stop - span.stop)
          < abs($1.range.start - span.start) + abs($1.range.stop - span.stop)
      }
    }
    if let said, said.start < said.stop, onScreen.map({ near(said, $0) }) ?? true {
      return nearest(bands.filter { $0.range.matches(said) }, to: said)
    }
    guard let onScreen, onScreen.start < onScreen.stop else { return nil }
    return nearest(bands.filter { near($0.range, onScreen) }, to: onScreen)
  }

  /// How far a span read from the screen's labels may be from the real one, either end: three of a 450-point sweep's
  /// steps, a kilohertz at least.
  public static func onScreenSlack(_ span: SweepRange) -> Int64 {
    max(1000, 3 * (span.stop - span.start) / 449)
  }

  /// The bands the menu starts with, in groups: common bands to look at with a tinySA Ultra, by where they are used.
  public static let builtIn: [[BandPreset]] = [
    [
      BandPreset(name: "FM radio", start: 87_500_000, stop: 108_000_000),
      BandPreset(name: "Airband", start: 118_000_000, stop: 137_000_000),
      BandPreset(name: "Marine VHF", start: 156_000_000, stop: 162_025_000),
    ],
    [
      BandPreset(name: "2 m amateur", start: 144_000_000, stop: 148_000_000),
      BandPreset(name: "70 cm amateur", start: 420_000_000, stop: 450_000_000),
    ],
    [
      BandPreset(name: "433 MHz ISM", start: 433_050_000, stop: 434_790_000),
      BandPreset(name: "868 MHz (Europe): LoRa, RFID", start: 863_000_000, stop: 870_000_000),
      BandPreset(name: "915 MHz (Americas): LoRa, RFID", start: 902_000_000, stop: 928_000_000),
      BandPreset(name: "2.4 GHz: Wi-Fi, Bluetooth", start: 2_400_000_000, stop: 2_483_500_000),
      BandPreset(name: "5 GHz Wi-Fi", start: 5_150_000_000, stop: 5_850_000_000),
    ],
    [
      BandPreset(name: "Cellular 700–900 MHz", start: 698_000_000, stop: 960_000_000),
      BandPreset(name: "ADS-B 1090 MHz", start: 1_085_000_000, stop: 1_095_000_000),
      BandPreset(name: "GPS L1", start: 1_565_000_000, stop: 1_586_000_000),
    ],
  ]
}

/// A span changed: what it was, and what the analyzer took (it rounds to its own steps, and keeps within its range).
public struct SweepChange: Equatable, Sendable {
  public let before: SweepRange
  public let after: SweepRange
}

/// Why the analyzer couldn't be asked.
public enum AnalyzerError: Error, Equatable, CustomStringConvertible, Sendable {
  /// Not on USB here: a feeding program has it, it is lent, unplugged.
  case unavailable(String)
  case failed(String)

  public var description: String {
    switch self {
    case let .unavailable(reason), let .failed(reason): return reason
    }
  }
}

/// A result handed from one thread to another.
final class SnapshotBox: @unchecked Sendable {
  private let lock = NSLock()
  private var value: Result<Snapshot, AnalyzerError>?
  func set(_ result: Result<Snapshot, AnalyzerError>) { lock.locked { value = result } }
  func get() -> Result<Snapshot, AnalyzerError>? { lock.locked { value } }
}

final class ConsoleBox: @unchecked Sendable {
  private let lock = NSLock()
  private var value: Result<ConsoleRun, AnalyzerError>?
  func set(_ result: Result<ConsoleRun, AnalyzerError>) { lock.locked { value = result } }
  func get() -> Result<ConsoleRun, AnalyzerError>? { lock.locked { value } }
}

final class ResultBox: @unchecked Sendable {
  private let lock = NSLock()
  private var value: Result<SweepChange, AnalyzerError>?
  func set(_ result: Result<SweepChange, AnalyzerError>) { lock.locked { value = result } }
  func get() -> Result<SweepChange, AnalyzerError>? { lock.locked { value } }
}
