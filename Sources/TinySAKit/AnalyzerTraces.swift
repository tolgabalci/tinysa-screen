import Foundation

/// The analyzer's four traces (a tinySA Ultra's TRACE menu): each shown or not, and drawn live or as one of its
/// calculations (CALC: a hold, a decay, an average). tinySA Screen's peaks follow trace 1, the yellow, and want it
/// live. The set-up the app suggests also holds trace 2, the green, in Max Decay (each peak held for a moment, then
/// fading), hidden while peaks are kept for under a minute (`hidesDecay`), and leaves traces 3 and 4 off. While the
/// analyzer's own markers hold their peaks on trace 2 (`AnalyzerMarkers.holdTrace`), Max Decay moves to trace 3.
public enum AnalyzerTraces {
  /// How many traces a tinySA Ultra has.
  public static let count = 4

  /// How a trace is drawn: each sweep's levels as measured (live: CALC › OFF on the analyzer), or one of its
  /// calculations.
  public enum Mode: Equatable, Sendable {
    case live, minHold, maxHold, maxDecay, average4, average16, average, quasiPeak
    /// Another the analyzer has (TABLE→TRACE's table, say), by the word it answers `calc N` with.
    case other(String)

    /// The ones the Trace menus offer: live first, then the analyzer's CALC menu's in its order, Max Decay beside Max
    /// Hold.
    public static let offered: [Mode] = [
      .live, .maxHold, .maxDecay, .minHold, .average4, .average16, .average, .quasiPeak,
    ]

    /// The word `calc N word` takes; nil for another, which the console can't set.
    public var command: String? {
      switch self {
      case .live: return "off"
      case .minHold: return "minh"
      case .maxHold: return "maxh"
      case .maxDecay: return "maxd"
      case .average4: return "aver4"
      case .average16: return "aver16"
      case .average: return "aver"
      case .quasiPeak: return "quasi"
      case .other: return nil
      }
    }

    /// From the analyzer's word for it, as `calc N` answers (" AVER4" with its space, "A16" for 16 sweeps); nil for
    /// none.
    public init?(answer: String) {
      let word = answer.trimmingCharacters(in: .whitespaces)
      guard !word.isEmpty, !word.contains(" ") else { return nil }
      switch word.uppercased() {
      case "OFF": self = .live
      case "MINH": self = .minHold
      case "MAXH": self = .maxHold
      case "MAXD": self = .maxDecay
      case "AVER4": self = .average4
      case "A16", "AVER16": self = .average16
      case "AVER": self = .average
      case "QUASI": self = .quasiPeak
      default: self = .other(word)
      }
    }

    /// From the word a command sets it with (`calc 2 maxd`); nil for one that isn't a mode (`log`, `lin`).
    init?(command word: String) {
      guard let mode = Self.offered.first(where: { $0.command == word.lowercased() }) else { return nil }
      self = mode
    }

    /// Its name in the app's menus.
    public var name: String {
      switch self {
      case .live: return "Live"
      case .minHold: return "Min Hold"
      case .maxHold: return "Max Hold"
      case .maxDecay: return "Max Decay"
      case .average4: return "Average of 4"
      case .average16: return "Average of 16"
      case .average: return "Average"
      case .quasiPeak: return "Quasi-Peak"
      case .other(let word): return word.prefix(1).uppercased() + word.dropFirst().lowercased()
      }
    }

    /// Its button on the analyzer, under TRACE › CALC.
    public var analyzerName: String {
      switch self {
      case .live: return "OFF"
      case .minHold: return "MIN HOLD"
      case .maxHold: return "MAX HOLD"
      case .maxDecay: return "MAX DECAY"
      case .average4: return "AVER 4"
      case .average16: return "AVER 16"
      case .average: return "AVER"
      case .quasiPeak: return "QUASI PEAK"
      case .other(let word): return word.uppercased() == "TABLE" ? "TABLE→TRACE" : word.uppercased()
      }
    }

    /// What it draws, for a menu item's tooltip.
    public var meaning: String {
      switch self {
      case .live: return "each sweep's levels as measured"
      case .minHold: return "the lowest level at each frequency since it was chosen"
      case .maxHold: return "the highest level at each frequency since it was chosen"
      case .maxDecay: return "each peak held for a moment, then fading at the decay set on the tinySA"
      case .average4: return "each frequency's level averaged over 4 sweeps"
      case .average16: return "each frequency's level averaged over 16 sweeps"
      case .average: return "each frequency's level averaged over as many sweeps as set on the tinySA"
      case .quasiPeak: return "the quasi-peak level used in EMC measurements"
      case .other: return "set on the tinySA"
      }
    }

    /// Whether it holds what it drew (a hold, a decay, an average): chosen again, it starts over.
    public var holds: Bool { self != .live && command != nil }
  }

  /// One trace: shown or not, and how it's drawn (nil while that isn't known).
  public struct Trace: Equatable, Sendable {
    public var on: Bool
    public var mode: Mode?

    public init(on: Bool, mode: Mode?) {
      self.on = on
      self.mode = mode
    }

    /// Shown, each sweep's levels as measured.
    public var live: Bool { on && mode == .live }

    /// "off", "live", "Max Decay"… for a tooltip; "on" when its mode isn't known.
    public var description: String {
      guard on else { return "off" }
      guard let mode else { return "on" }
      return mode == .live ? "live" : "in \(mode.name)"
    }
  }

  /// The four traces, as read from the analyzer or after the commands sent since.
  public struct State: Equatable, Sendable {
    /// Trace 1 first.
    public var traces: [Trace]

    public init(_ traces: [Trace]) {
      self.traces = traces
    }

    /// Trace `n`, 1 to 4.
    public subscript(n: Int) -> Trace {
      get { traces[n - 1] }
      set { traces[n - 1] = newValue }
    }
  }

  /// The commands that read the state: `trace` (a line for each trace that's on), then each trace's `calc` (its usage,
  /// then its mode). They change nothing.
  public static let read = ["trace"] + (1...count).map { "calc \($0)" }

  /// The state from the replies to `read`, in its order; nil when they aren't the analyzer's answers to it.
  public static func state(from replies: [String]) -> State? {
    guard replies.count == read.count else { return nil }
    var traces: [Trace] = []
    for n in 1...count {
      let lines = replies[n].split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
      // Its usage first: an answer to `calc N`, not another command's.
      guard let first = lines.first, first.lowercased().hasPrefix("usage: calc") else { return nil }
      let mode = lines.count > 1 ? Mode(answer: lines[lines.count - 1]) : nil
      traces.append(Trace(on: AnalyzerMarkers.traceOn(n, in: replies[0]), mode: mode))
    }
    return State(traces)
  }

  /// The commands that turn trace `n` off.
  public static func off(_ n: Int) -> [String] { ["trace \(n) view off"] }

  /// The commands that show trace `n` drawn `mode`: on, not frozen (TRACE › FREEZE), and its calc set. A hold set
  /// again starts over, its data cleared. A mode the console can't set: nothing.
  public static func show(_ n: Int, _ mode: Mode) -> [String] {
    guard let word = mode.command else { return [] }
    return ["trace \(n) view on", "trace \(n) freeze off", "calc \(n) \(word)"]
  }

  /// The traces shown that hold what they drew (a hold, a decay, an average), by number.
  public static func holding(_ state: State) -> [Int] {
    (1...count).filter { state[$0].on && state[$0].mode?.holds == true }
  }

  /// The command that starts the traces' holds over, a clean start's: `calc N` with trace N's own mode, Trace 2's
  /// where it can be set. The firmware takes a trace's CALC chosen again as a clear (v1.4-345, sa_core.c set_average:
  /// "Clear calc on second click"), and the sweep after it starts every trace's calculation over, not only that one's
  /// (a frozen trace keeps its picture). Nil when no trace shown holds anything.
  public static func startOver(_ state: State) -> String? {
    guard !holding(state).isEmpty else { return nil }
    for n in [2, 1, 3, 4] {
      if let word = state[n].mode?.command { return "calc \(n) \(word)" }
    }
    return nil
  }

  /// The commands that make trace 1 live: the window's one-click fix while its peaks wait for it.
  public static let traceOneLive = show(1, .live)

  /// The set-up tinySA Screen suggests, trace 1 first: trace 1 live, trace 2 in Max Decay, traces 3 and 4 off.
  public static let suggested = [
    Trace(on: true, mode: .live), Trace(on: true, mode: .maxDecay), Trace(on: false, mode: .live),
    Trace(on: false, mode: .live),
  ]

  /// The longest Peak hold time, in seconds, under which the suggested set-up hides Max Decay's trace.
  public static let shortHold = 60

  /// Whether the suggested set-up hides Max Decay's trace (`suggested(hidingDecay:keeping:)`): while peaks are kept
  /// (the window's Peak hold, or the analyzer's own markers holding theirs) for under a minute, `holdSeconds` being the
  /// Peak hold time (0 for until cleared). Max Decay holds a level about 20 sweeps (about 20 s while the live screen
  /// streams, firmware v1.4-345's default DECAY), then lets it fall 0.5 dB a sweep, so with a 30 s hold the green
  /// starts fading just before its peak's label goes, which looks like a fault. The console can't set DECAY.
  public static func hidesDecay(peaksKept: Bool, holdSeconds: Int) -> Bool {
    peaksKept && holdSeconds > 0 && holdSeconds < shortHold
  }

  /// The trace the suggested set-up has in Max Decay: trace 2, or trace 3 while the analyzer's own markers hold their
  /// peaks on trace 2 (`kept`, `AnalyzerMarkers.holdTrace`).
  public static func decayTrace(keeping kept: Int?) -> Int {
    kept == AnalyzerMarkers.holdTrace ? AnalyzerMarkers.decayTrace : 2
  }

  /// The suggested set-up, trace 1 first, Max Decay's trace (`decayTrace`) hidden (`hidden`) or shown, the others off
  /// (trace `kept`, the markers', is left as it is). Hidden, it stays in Max Decay: the firmware calculates every trace
  /// that isn't frozen, shown or not (v1.4-345, sa_core.c), so `data 1` still reads trace 2's decay, and `trace N view
  /// off|on` starts nothing over (it sets the trace's flag, not `dirty`).
  public static func suggested(hidingDecay hidden: Bool, keeping kept: Int? = nil) -> [Trace] {
    var traces = [Trace(on: true, mode: .live)] + Array(repeating: Trace(on: false, mode: .live), count: count - 1)
    traces[decayTrace(keeping: kept) - 1] = Trace(on: !hidden, mode: .maxDecay)
    return traces
  }

  /// Whether trace `n` is `have` as suggested: on or off, and its mode where that shows or counts (a trace on, and a
  /// hidden Max Decay, which `data 1` or `trace 3 value` reads; one not read isn't counted). An off trace's mode
  /// otherwise doesn't show.
  public static func isSuggested(_ have: Trace, _ n: Int, hidingDecay hidden: Bool = false, keeping kept: Int? = nil)
    -> Bool
  {
    let want = suggested(hidingDecay: hidden, keeping: kept)[n - 1]
    guard have.on == want.on else { return false }
    if want.on { return have.mode == want.mode }
    return n != decayTrace(keeping: kept) || have.mode == nil || have.mode == want.mode
  }

  /// How trace `n` is, said where it isn't as suggested ("Trace 2 is off"). Max Decay's trace wanted hidden says that
  /// it's on, or the mode it's off in: "Trace 2 is on in Max Decay", "Trace 2 is off with CALC OFF".
  public static func differs(_ have: Trace, _ n: Int, hidingDecay hidden: Bool = false, keeping kept: Int? = nil)
    -> String
  {
    guard n == decayTrace(keeping: kept), hidden else { return "Trace \(n) is \(have.description)" }
    let mode = have.mode.map { $0 == .live ? " with CALC OFF" : " in \($0.name)" } ?? ""
    return "Trace \(n) is \(have.on ? "on" : "off")\(mode)"
  }

  /// Whether `state` is the suggested set-up: each trace on or off as suggested, in its mode where that shows or counts
  /// (`isSuggested`). Trace `kept` isn't counted (the analyzer's own markers hold their peaks on it).
  public static func isSetUp(_ state: State, keeping kept: Int? = nil, hidingDecay hidden: Bool = false) -> Bool {
    (1...count).allSatisfy { n in n == kept || isSuggested(state[n], n, hidingDecay: hidden, keeping: kept) }
  }

  /// The commands that put the traces as suggested from `state`, all of them when it isn't known; trace `kept` left
  /// as it is. A trace already as suggested is only unfrozen: a decay already running isn't started over. Traces off
  /// get their calc off too, so ENABLE at the analyzer brings them back live; a hidden Max Decay keeps its decay.
  public static func setUp(from state: State?, keeping kept: Int? = nil, hidingDecay hidden: Bool = false)
    -> [String]
  {
    setUp(from: state, only: Set((1...count).filter { $0 != kept }), hidingDecay: hidden, keeping: kept)
  }

  /// The same for `traces` alone (by number), the others left as they are.
  public static func setUp(
    from state: State?, only traces: Set<Int>, hidingDecay hidden: Bool = false, keeping kept: Int? = nil
  ) -> [String] {
    var commands: [String] = []
    let suggested = suggested(hidingDecay: hidden, keeping: kept)
    for n in 1...count where traces.contains(n) {
      let want = suggested[n - 1]
      let have = state?[n]
      if want.on {
        if have?.on != true { commands.append("trace \(n) view on") }
        commands.append("trace \(n) freeze off")
        if have?.mode != want.mode, let word = want.mode?.command { commands.append("calc \(n) \(word)") }
      } else {
        if have?.mode != want.mode, let word = want.mode?.command { commands.append("calc \(n) \(word)") }
        commands.append("trace \(n) freeze off")
        if have?.on != false { commands.append("trace \(n) view off") }
      }
    }
    return commands
  }

  /// The state after `commands` went (the app's, or another program's): `trace N view on|off` and `calc N mode`
  /// applied; nil when one changed the traces in a way not followed here (`calc` without a trace's number sets the one
  /// the analyzer's TRACE menu has chosen; a `menu` press; `trace N copy`), so they're read again.
  public static func applying(_ commands: [String], to state: State) -> State? {
    var state = state
    for line in commands {
      let words = line.split(separator: " ").map { $0.lowercased() }
      guard let word = words.first else { continue }
      switch word {
      case "trace":
        guard words.count >= 3, let n = Int(words[1]), (1...count).contains(n) else { continue }
        switch words[2] {
        case "view":
          guard words.count == 4, ["on", "off"].contains(words[3]) else { return nil }
          state[n].on = words[3] == "on"
        case "freeze", "value": continue
        default: return nil  // copy, subtract: another trace's levels
        }
      case "calc":
        guard words.count >= 2 else { continue }
        guard let n = Int(words[1]) else {
          if Mode(command: words[1]) != nil { return nil }  // the menu's chosen trace
          continue
        }
        guard (1...count).contains(n), words.count == 3 else { continue }
        if let mode = Mode(command: words[2]) { state[n].mode = mode }
      case "menu":
        if pressesTrace(words) { return nil }
      case "load", "recall", "reset":
        return nil
      default:
        continue
      }
    }
    return state
  }

  /// Whether a `menu` press may change the traces: any but the top menu's PAUSE (`menu 1`) and DISPLAY › WATERFALL
  /// (`menu 6 2`); `menu` alone only closes a menu.
  private static func pressesTrace(_ words: [String]) -> Bool {
    words.count > 1 && words != ["menu", "1"] && words != ["menu", "6", "2"]
  }

  /// Whether a command may change the traces: a program's, after which they're followed (`applying`) or read again.
  public static func mayChange(_ line: String) -> Bool {
    let words = line.split(separator: " ").map { $0.lowercased() }
    switch words.first {
    // `trace N value` reads a trace's levels: no change.
    case "trace": return words.count > 1 && !(words.count == 2 && Int(words[1]) != nil) && !words.contains("value")
    case "calc": return words.count > 1 && !(words.count == 2 && Int(words[1]) != nil)
    case "menu": return pressesTrace(words)
    case "load", "recall", "reset": return true
    default: return false
    }
  }
}
