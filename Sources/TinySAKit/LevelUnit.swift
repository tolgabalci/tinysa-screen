import Foundation

/// The tinySA's level unit (LEVEL › UNIT), as `trace` lists it: "dBm", "dBmV", "dBµV", "dBV", "Vrms", "Vpp", "W" or
/// "RAW". Its levels are what `data` prints, the graph's labels say and the markers' readouts show (firmware v1.4-345,
/// plot.c `value`); `trace N value` and the hold's own margins work in decibels. The decibel units stand a fixed number
/// of decibels over dBm, the same 10 dB a division on the graph; the others aren't decibels, and the app reads and
/// writes nothing in them.
public struct LevelUnit: Hashable, Sendable {
  /// As the tinySA lists it, its µ as µ.
  public let name: String

  public init(_ name: String) {
    self.name = name
  }

  /// From `trace`'s list ("1: dBm 10.0 10.0"; the analyzer's font has its µ at character 0x1D, `AnalyzerSetup.unit`
  /// reads it as µ); nil for an empty name.
  public init?(listed: String) {
    let name = listed.replacingOccurrences(of: "\u{1D}", with: "µ").replacingOccurrences(of: "dBuV", with: "dBµV")
    guard !name.isEmpty else { return nil }
    self.init(name)
  }

  public static let dBm = LevelUnit("dBm")

  /// A decibel unit: levels in it are decibels over a fixed level.
  public var isDecibels: Bool { offset != nil }

  /// The decibels it stands over dBm (plot.c `value`: 50 Ω): 0 for dBm, 46.99 for dBmV, 106.99 for dBµV, −13.01 for
  /// dBV; nil for the others.
  public var offset: Double? {
    let fifty = 20 * log10(50.0.squareRoot())
    switch name {
    case "dBm": return 0
    case "dBmV": return 30 + fifty
    case "dBµV": return 90 + fifty
    case "dBV": return -30 + fifty
    default: return nil
    }
  }

  /// A print of the unit as the tinySA Ultra's screen writes it, under the reference level at the panel's top left (the
  /// first 28 columns: "mVrms" the widest, to column 25), each pixel lit or not, whatever its colour (green when the
  /// reference level is set by hand, white on AUTO). Another unit draws another print, so a change shows on the next
  /// picture, without a word to the tinySA. Not the graph, from column 30: the markers' readouts there (a marker's ▶)
  /// and the trace change from one picture to the next. Nil for another screen's size, or with nothing drawn there.
  /// The unit's line is found, not taken at fixed rows: the panel's lines are 16 rows apart ("dBm" in rows 16 to 22),
  /// and closer with one more line in the panel (12 apart with the trigger's ARMED or CALC's "Calc: TABLE", "dBm" in
  /// rows 12 to 18), which read at fixed rows looked like another unit, and the peaks started over (v1.4-345). The
  /// print is the 9 rows from the one above the line's first lit row (rows 15 to 23 as the panel usually is), each
  /// unit's name having a capital or a tall letter in its first row, and µ's tail in its last.
  public static func print(on screen: Snapshot) -> UInt64? {
    guard screen.width == 480, screen.height == 320 else { return nil }
    // The reference level's figures are rows 0 to 6: the unit's line is the next one lit.
    func lit(_ y: Int) -> UInt32 {
      var bits: UInt32 = 0
      for x in 0..<28 {
        let (r, g, b) = screen.rgb(x: x, y: y)
        if r > 150 || g > 150 || b > 150 { bits |= 1 << UInt32(x) }
      }
      return bits
    }
    guard let top = (8..<26).first(where: { lit($0) != 0 }) else { return nil }
    var hash: UInt64 = 14_695_981_039_346_656_037
    for y in (top - 1)..<(top + 8) {
      hash = (hash ^ UInt64(lit(y))) &* 1_099_511_628_211
    }
    return hash
  }
}

/// What the app knows of the tinySA's level unit now, from the pictures and the tinySA's own list (`trace`). Each
/// picture's print of the unit (`LevelUnit.print`) shows a change at once: the unit is then the one named with that
/// print before, or not known until the tinySA lists it (`wantsListing`, asked again every few seconds until it does).
/// Thread-safe.
public final class UnitWatch: @unchecked Sendable {
  private let lock = NSLock()
  private var current: LevelUnit?
  private var print: UInt64?
  private var names: [UInt64: LevelUnit] = [:]
  private var askedAt: Date?

  /// The unit changed: the new one, or nil while it isn't known. Called on the thread that saw it.
  public var onChange: (@Sendable (LevelUnit?) -> Void)?
  /// Ask the tinySA for its list (`trace`), and tell `listed` what it says.
  public var wantsListing: (@Sendable () -> Void)?
  /// Whether it may be asked now (false: another read lists it first, as the set-up made as the tinySA is found does).
  public var mayList: @Sendable () -> Bool = { true }
  /// How long before asking again while the unit isn't known.
  public static let askAgain: TimeInterval = 5

  public init() {}

  /// The unit as known now; nil when it isn't.
  public var unit: LevelUnit? { lock.locked { current } }

  /// A picture at `time`: one marked as maybe stale (`Snapshot.levelsMayBeStale`), or of another screen than the graph
  /// (a keypad over it), says nothing.
  public func seen(_ screen: Snapshot, at time: Date = Date()) {
    // The graph's own panel only: a keypad, the file browser or another screen draws something else there.
    guard !screen.levelsMayBeStale, [.graph, .menu].contains(ScreenState.of(screen)),
      let print = LevelUnit.print(on: screen)
    else { return }
    let (changed, isDue) = lock.locked { () -> (LevelUnit??, Bool) in
      var changed: LevelUnit??
      if print != self.print {
        // The first print after a listing named none: the unit listed is this print's.
        if self.print == nil, names[print] == nil, let current { names[print] = current }
        self.print = print
        let known = names[print]
        if known != current || current == nil {
          current = known
          changed = .some(known)
        }
        if known == nil { askedAt = nil }
      }
      return (changed, due(at: time))
    }
    // Asked outside the lock (`mayList` may take another), and noted as asked only when it was.
    let ask = isDue && mayList() && lock.locked { () -> Bool in
      guard due(at: time) else { return false }
      askedAt = time
      return true
    }
    if let changed { onChange?(changed) }
    if ask { wantsListing?() }
  }

  /// Whether to ask for the list now: the unit not known, not asked for `askAgain`, and asking allowed.
  private func due(at time: Date) -> Bool {
    current == nil && askedAt.map { time.timeIntervalSince($0) >= Self.askAgain } ?? true
  }

  /// The tinySA listed its unit (nil: it listed no trace, so none). Named with the latest picture's print.
  public func listed(_ unit: LevelUnit?) {
    let changed = lock.locked { () -> Bool in
      guard let unit else { return false }
      if let print { names[print] = unit }
      guard unit != current else { return false }
      current = unit
      return true
    }
    if changed { onChange?(unit) }
  }
}
