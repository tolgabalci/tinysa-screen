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
  /// How many times faster than real time it plays, 1 to 20: 10 until a GIF is saved with another.
  var speed: Double
  /// Frames a second at most when it plays faster, 1 to 10; nil: every frame.
  var framesPerSecond: Int?
  /// How long the peak hold keeps each level (one of `GIFHold.choices`): the entire recording (0) until a GIF is saved
  /// with another, whatever the window's hold.
  var holdSeconds: Int
  /// How many of the highest peaks the GIF labels: 10 until a GIF is saved with another, whatever Settings' number.
  var peakCount: Int
  /// Which tops get labels: Settings' (Minimum height, Relative height), never kept with the GIF's own choices.
  var rule = PeakRule.standard
  /// Allow label overflow (`GIFOptions.labelsAbove`): on unless chosen off.
  var labelsAbove = true
  /// Light or dark, as chosen in the editor for the GIF at hand: never kept for the next one. Nil as Settings › GIFs ›
  /// Appearance has it as the GIF is made, the window's unless another is chosen, as the theme colour is the one then.
  var appearance: PictureAppearance?

  static let labelOverflowTitle = "Allow label overflow"
  static let labelOverflowTip =
    "Labels can go above the analyzer's screen in the GIF, which is then as tall as the room they used."

  /// As the last GIF saved or copied from the editor left them; Settings' (or the defaults) for those never kept.
  static func kept(in defaults: UserDefaults = Preferences.defaults) -> GIFChoices {
    typealias Key = Preferences.Key
    let frames = defaults.integer(forKey: Key.gifFramesPerSecond)
    let hold = defaults.integer(forKey: Key.gifHoldSeconds)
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
      holdSeconds: GIFHold.choices.contains(hold) ? hold : 0,
      peakCount: min(max(defaults.integer(forKey: Key.gifPeakCount), 0), PeakHold.mostPeaks),
      rule: Preferences.peakRule(in: defaults), labelsAbove: Preferences.gifAllowLabelOverflow(in: defaults))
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
    defaults.set(holdSeconds, forKey: Key.gifHoldSeconds)
    defaults.set(peakCount, forKey: Key.gifPeakCount)
    defaults.set(labelsAbove, forKey: Key.gifAllowLabelOverflow)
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
    let appearance = appearance ?? Preferences.pictureAppearance()
    var options = GIFOptions(
      scale: scale, showsDate: showsDate, showsTime: showsTime, showsElapsed: showsElapsed,
      showsProgress: showsProgress, showsSpeed: showsSpeed, loops: loops,
      pauseAtEnd: TimeInterval(endPause), speed: speed,
      framesPerSecond: effectiveFramesPerSecond, peaks: hasPeaks ? Preferences.gifPeakLook(peaks, in: appearance) : nil)
    options.labelsAbove = labelsAbove
    options.appearance = appearance
    return options
  }

  /// A strip under the screen (the date, the time, the elapsed time or the progress bar).
  var hasCaption: Bool { options(hasPeaks: false).hasCaption }

  /// How the GIF holds its peaks.
  var hold: GIFHold { GIFHold(seconds: holdSeconds, fresh: freshPeaks, count: peakCount, rule: rule) }
}
