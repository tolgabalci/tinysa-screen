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
  /// only notes it (the check at launch offers what differs).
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
  /// because the person turned their Trace 2 off (`hidByPerson`), which stays off.
  static func afterMarkersOff(hidByPerson: Bool, held: Int?) -> Bool {
    !(hidByPerson && held == AnalyzerMarkers.holdTrace)
  }
}
