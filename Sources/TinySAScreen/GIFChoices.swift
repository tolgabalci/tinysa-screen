import Foundation
import TinySAKit

/// The recording editor's choices for a GIF, all but the part it keeps: as the last GIF saved or copied from the editor
/// left them, and kept again only when one is (Cancel keeps none). Settings shows those it has (the resolution, the
/// labels, Loop and the pause); Stop & Save makes its GIF with them all.
struct GIFChoices: Equatable {
  /// 2: each of the screen's pixels as 2 × 2 (Large); 1: Actual.
  var scale: Int
  var showsDate: Bool
  var showsTime: Bool
  var showsElapsed: Bool
  var showsProgress: Bool
  var showsSpeed: Bool
  var loops: Bool
  /// Seconds the last frame is held, 0 to 10.
  var pauseAtEnd: Int
  var peaks: GIFPeaks
  /// New peak capture at the start: the GIF's peak hold starts over where the GIF starts.
  var freshPeaks: Bool
  /// How many times faster than real time it plays, 1 to 20.
  var speed: Double
  /// Frames a second at most when it plays faster, 1 to 10; nil: every frame.
  var framesPerSecond: Int?
  /// How long the peak hold keeps each level (one of `GIFHold.choices`); nil until one is chosen: the choice nearest
  /// the window's hold when the recording stopped.
  var holdSeconds: Int?
  /// How many of the highest peaks the GIF labels; Settings' number until a GIF is saved with another.
  var peakCount: Int

  /// As the last GIF saved or copied from the editor left them; Settings' (or the defaults) for those never kept.
  static func kept(in defaults: UserDefaults = Preferences.defaults) -> GIFChoices {
    typealias Key = Preferences.Key
    let frames = defaults.integer(forKey: Key.gifFramesPerSecond)
    let hold = defaults.object(forKey: Key.gifHoldSeconds) as? Int
    let count = defaults.object(forKey: Key.gifPeakCount) as? Int ?? defaults.integer(forKey: Key.peakCount)
    return GIFChoices(
      scale: defaults.integer(forKey: Key.gifScale) == 1 ? 1 : 2,
      showsDate: defaults.bool(forKey: Key.gifShowsDate), showsTime: defaults.bool(forKey: Key.gifShowsTime),
      showsElapsed: defaults.bool(forKey: Key.gifShowsElapsed),
      showsProgress: defaults.bool(forKey: Key.gifShowsProgress),
      showsSpeed: defaults.bool(forKey: Key.gifShowsSpeed), loops: defaults.bool(forKey: Key.gifLoops),
      pauseAtEnd: min(max(defaults.integer(forKey: Key.gifPauseAtEnd), 0), 10),
      peaks: GIFPeaks(rawValue: defaults.string(forKey: Key.gifPeaks) ?? "") ?? .labels,
      freshPeaks: defaults.bool(forKey: Key.gifFreshPeaks),
      speed: min(max(defaults.double(forKey: Key.gifSpeed), 1), 20).rounded(),
      framesPerSecond: (1...10).contains(frames) ? frames : nil,
      holdSeconds: hold.flatMap { GIFHold.choices.contains($0) ? $0 : nil },
      peakCount: min(max(count, 0), PeakHold.mostPeaks))
  }

  /// Kept for the next GIF: a GIF saved or copied from the editor.
  func keep(in defaults: UserDefaults = Preferences.defaults) {
    typealias Key = Preferences.Key
    defaults.set(scale, forKey: Key.gifScale)
    defaults.set(showsDate, forKey: Key.gifShowsDate)
    defaults.set(showsTime, forKey: Key.gifShowsTime)
    defaults.set(showsElapsed, forKey: Key.gifShowsElapsed)
    defaults.set(showsProgress, forKey: Key.gifShowsProgress)
    defaults.set(showsSpeed, forKey: Key.gifShowsSpeed)
    defaults.set(loops, forKey: Key.gifLoops)
    defaults.set(pauseAtEnd, forKey: Key.gifPauseAtEnd)
    defaults.set(peaks.rawValue, forKey: Key.gifPeaks)
    defaults.set(freshPeaks, forKey: Key.gifFreshPeaks)
    defaults.set(speed, forKey: Key.gifSpeed)
    defaults.set(framesPerSecond ?? 0, forKey: Key.gifFramesPerSecond)
    if let holdSeconds {
      defaults.set(holdSeconds, forKey: Key.gifHoldSeconds)
    } else {
      defaults.removeObject(forKey: Key.gifHoldSeconds)
    }
    defaults.set(peakCount, forKey: Key.gifPeakCount)
  }

  /// Frames a second: every frame at the GIF's own speed.
  var effectiveFramesPerSecond: Int? { speed > 1 ? framesPerSecond : nil }

  /// Seconds the GIF holds its last frame: as chosen while it loops. Played once (Loop off) it stops there for good,
  /// so no pause is chosen: 2 s, which puts END OF RECORDING under it, as a GIF that pauses before it loops has.
  var endPause: Int { loops ? min(max(pauseAtEnd, 0), 10) : 2 }

  /// How long the GIF plays: played once, it stops on its last frame, no pause counted.
  func playingTime(of duration: TimeInterval) -> TimeInterval {
    let options = options(hasPeaks: false)
    return loops ? options.playingTime(of: duration) : duration / options.playingSpeed
  }

  /// How the GIF looks and plays: its peaks drawn as chosen where the recording has them.
  func options(hasPeaks: Bool) -> GIFOptions {
    GIFOptions(
      scale: scale, showsDate: showsDate, showsTime: showsTime, showsElapsed: showsElapsed,
      showsProgress: showsProgress, showsSpeed: showsSpeed, loops: loops,
      pauseAtEnd: TimeInterval(endPause), speed: speed,
      framesPerSecond: effectiveFramesPerSecond, peaks: hasPeaks ? Preferences.gifPeakLook(peaks) : nil)
  }

  /// A strip under the screen (the date, the time, the elapsed time or the progress bar).
  var hasCaption: Bool { options(hasPeaks: false).hasCaption }

  /// The peak hold time for a GIF of `clip`: the one chosen, else the choice nearest the window's hold when the
  /// recording stopped (Settings' where the hold was never on; a minute where that was shorter).
  func holdSeconds(for clip: Clip) -> Int {
    holdSeconds ?? GIFHold.choice(for: clip.lastHoldSeconds ?? Preferences.peakWindowSeconds)
  }

  /// How a GIF of `clip` holds its peaks.
  func hold(for clip: Clip) -> GIFHold {
    GIFHold(seconds: holdSeconds(for: clip), fresh: freshPeaks, count: peakCount)
  }
}
