import Foundation

/// When the peaks' sounds play (Settings › Peaks › Peak enter sound and Peak leave sound): one sound a picture, the
/// enter sound for labels that came and the leave sound for labels gone (`NewLabels`). The enter sound always wins: a
/// picture with both plays the enter sound, a leave never cuts an enter that's playing, and an enter cuts a leave. A
/// sound cuts one of its own kind that's playing and plays again from its start.
public struct PeakSoundRules: Sendable {
  public enum Sound: Hashable, Sendable {
    case enter
    case leave
  }

  /// What plays now, and until when.
  private var playing: (sound: Sound, until: TimeInterval)?

  public init() {}

  /// What a picture plays, if anything, the one playing stopped for it: `entered`, labels came on it; `left`, labels
  /// went for good. `enter` and `leave`: how long each chosen sound plays, nil where none is chosen. `now`: seconds,
  /// on any steady clock.
  public mutating func next(
    entered: Bool, left: Bool, enter: TimeInterval?, leave: TimeInterval?, now: TimeInterval
  ) -> Sound? {
    if let playing, now >= playing.until { self.playing = nil }
    if entered, let enter {
      playing = (.enter, now + enter)
      return .enter
    }
    // With no enter sound chosen, a picture's leave sounds as if none had come.
    guard left, let leave, playing?.sound != .enter else { return nil }
    playing = (.leave, now + leave)
    return .leave
  }
}
