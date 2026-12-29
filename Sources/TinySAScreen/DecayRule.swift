import TinySAKit

/// When the window hides or shows the tinySA's Max Decay as the rule has it (`AnalyzerTraces.hidesDecay`: peaks kept
/// for under a minute): as the person's Peaks, Peak hold and Peak hold time change it, not as the markers' own commands
/// move Max Decay between Traces 2 and 3 (they put it right once they're done), and once what kept it from acting is
/// over (a program holding the tinySA or working with it, no tinySA on USB, a set-up under way, a failure).
struct DecayRule: Equatable {
  enum Step: Equatable {
    case nothing
    /// Noted as it is, not acted on: the markers chosen or let go, whose commands do it.
    case noted
    /// Max Decay hidden or shown, said over the picture when `announce` (a change of the person's).
    case act(hidden: Bool, announce: Bool)
  }

  /// The rule as last acted on (nil before the first look, at launch), and whether the tinySA's markers were chosen.
  private(set) var acted: Bool?
  private(set) var markers = false
  /// It wasn't acted on when it should have been: it is at the next look.
  private(set) var pending = false

  /// A look, as the settings change, a program lets go, a set-up ends or the tinySA is found: what to do. The first
  /// only notes it (the first find of a launch then applies the rule: `AppDelegate.analyzerFound`).
  mutating func look(hidden: Bool, markers: Bool) -> Step {
    guard let acted else {
      done(hidden: hidden, markers: markers)
      return .nothing
    }
    if markers != self.markers, !pending {
      done(hidden: hidden, markers: markers)
      return .noted
    }
    guard hidden != acted || pending else { return .nothing }
    return .act(hidden: hidden, announce: hidden != acted)
  }

  /// Acted on: hidden or shown, already so, or left alone (in another mode on purpose); or noted as it is (its trace
  /// not in Settings › Recommended Setup, a Trace 2 the person turned off left off, a set-up that set it).
  mutating func done(hidden: Bool, markers: Bool) {
    acted = hidden
    self.markers = markers
    pending = false
  }

  /// Not acted on now: at the next look.
  mutating func waits() { pending = true }

  /// Whether Max Decay is hidden or shown as the rule has it once the tinySA's markers are off: not when they went
  /// because the person turned their Trace 2 off (`hidByPerson`), which stays off, nor when they held no trace and only
  /// went as a measurement ended, where Max Decay stays as the person has it.
  static func afterMarkersOff(hidByPerson: Bool, held: Int?) -> Bool {
    !(hidByPerson && (held == nil || held == AnalyzerMarkers.holdTrace))
  }
}

extension DecayRule {
  /// What the rule goes by: the Peaks menu's choice ("none", "markers", or how Peak hold shows its peaks: "labels",
  /// "box", "list") and whether Peak hold time is under a minute (`AnalyzerTraces.shortHold`: Until Cleared isn't),
  /// counted only while peaks are kept: with Peaks › None the rule shows Max Decay whatever the time, so a crossing
  /// there changes nothing.
  struct Basis: Equatable {
    /// The Peaks menu's None: no peaks kept.
    static let none = "none"

    var peaks: String
    var underAMinute: Bool

    init(peaks: String, underAMinute: Bool) {
      self.peaks = peaks
      self.underAMinute = underAMinute
    }

    init(peaks: String, holdSeconds: Int) {
      let kept = peaks != Self.none
      self.init(peaks: peaks, underAMinute: kept && holdSeconds > 0 && holdSeconds < AnalyzerTraces.shortHold)
    }
  }

  /// Max Decay shown or hidden with the toolbar's Max Decay button: the person's own choice, which wins over the rule
  /// while what the rule goes by stays as it was then (`basis`). Another Peaks choice, or Peak hold time crossing 1
  /// minute while peaks are kept, ends it, and the rule applies again.
  struct Choice: Equatable {
    var hidden: Bool
    var basis: Basis
  }

  /// Whether Max Decay is hidden as wanted now: as the person chose with its button while that choice stands, else as
  /// the rule has it (`rule`).
  static func hidden(rule: Bool, choice: Choice?, basis: Basis) -> Bool {
    guard let choice, choice.basis == basis else { return rule }
    return choice.hidden
  }
}

/// The toolbar's Max Decay button, as the tinySA shows its Max Decay trace (`AnalyzerTraces.decayTrace`: Trace 2, or
/// Trace 3 while the tinySA's markers hold their peaks on Trace 2). On while that trace is shown in Max Decay, and
/// dimmed where the window can't set the traces (no tinySA Ultra over USB, a program holding it, a feeder's pictures).
/// A click shows or hides the trace with `trace N view on|off` alone, which restarts nothing: a trace in another mode is
/// left as it is (setting Max Decay would restart every trace's hold), and the click says how to choose it.
struct DecayButton: Equatable {
  /// The trace Max Decay is on.
  var trace: Int
  /// That trace as last read or followed; nil while not known.
  var state: AnalyzerTraces.Trace?
  /// Why the traces can't be set from here now, or nil.
  var unavailable: String?
  /// A click's hide (true) or show (false) on its way to the tinySA, shown at once.
  var asked: Bool?

  /// Pressed in: Max Decay's trace shown, in Max Decay (or asked to show).
  var on: Bool {
    if let asked { return !asked }
    return state?.on == true && state?.mode == .maxDecay
  }

  /// It can be clicked: the traces can be set from here, or a click is on its way.
  var enabled: Bool { unavailable == nil || asked != nil }

  /// What a click does.
  enum Click: Equatable {
    /// Nothing sent: said why.
    case refused(String)
    /// The trace hidden (true) or shown (false).
    case set(hidden: Bool)
    /// A click already on its way: this one waits for it, nothing sent.
    case busy
  }

  /// A click now: the trace hidden while it's shown, else shown. Not known yet, it's shown (read first, the switch
  /// does nothing when it already is).
  var click: Click {
    if asked != nil { return .busy }
    if let unavailable { return .refused(unavailable) }
    if let note = otherMode { return .refused(note) }
    return .set(hidden: state?.on == true)
  }

  /// The trace on in another mode or off in one (a mode known, not Max Decay): what to do to have Max Decay there.
  var otherMode: String? {
    guard let state, let mode = state.mode, mode != .maxDecay else { return nil }
    return Self.otherMode(trace: trace, state)
  }

  /// "Trace 2 is in Average of 16. To use Max Decay, choose it from the Trace 2 menu."
  static func otherMode(trace n: Int, _ state: AnalyzerTraces.Trace) -> String {
    let now = state.on ? state.description : "off" + (state.mode == .live ? "" : " in \(state.mode?.name ?? "")")
    return "Trace \(n) is \(now). To use Max Decay, choose it from the Trace \(n) menu."
  }

  /// Its tooltip: what it does, the rule, and why it can't be used now or what the trace is instead.
  var tip: String {
    let name = "Trace \(trace) in \(TraceController.colourNames[trace - 1])"
    var tip =
      Shortcut.maxDecay.text + "\n"
      + "Shows or hides the tinySA's Max Decay trace, \(name). It holds each peak for a moment, then lets it fade. "
      + "While peaks are held for under a minute, \(Edition.name) hides it, as its fade would be out of step with them. "
      + "A choice made here stays until the Peaks choice changes or, while peaks are kept, Peak hold time crosses 1 "
      + "minute. On the tinySA, "
      + "TRACE › TRACE \(trace) selects it and ENABLE shows or hides it."
    if let note = otherMode { tip += "\n\n" + note }
    if let unavailable { tip += "\n\n" + unavailable }
    return tip
  }

  /// What VoiceOver says of it beside its name.
  var accessibilityValue: String {
    guard let state else { return "Trace \(trace), not read yet" }
    if otherMode != nil { return "Trace \(trace) \(state.description)" }
    return "Trace \(trace) \(on ? "shown" : "hidden")"
  }
}
