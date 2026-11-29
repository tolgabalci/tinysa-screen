import Foundation

/// Whether tinySA Screen's own peaks wait (not drawn in the window, screenshots or GIFs, the list left as it is) while
/// the analyzer's markers are going off, so the two never show together. Its peaks are what's chosen; the markers were
/// asked off, by a feeder that follows the window's choice (`FeedMarkers`) or by the app's own command (over USB, or
/// through a lend), and aren't known off yet. Never for long: a word late or lost doesn't hold the peaks back for good.
public struct MarkersWait: Equatable, Sendable {
  /// The analyzer's own markers are what's chosen (Peaks › The tinySA's Own Markers): nothing waits.
  public var markersChosen: Bool
  /// A feeding program's pictures (not the analyzer's own, over USB here: through a lend to the app, say).
  public var fed: Bool
  /// What a feeder that follows the choice says it did ("on", "off"); nil from one that doesn't, or with none.
  public var feederSays: String?
  /// Until when the app waits for the markers it asked off (its own command, or a following feeder through a lend);
  /// nil once they're known off.
  public var offUntil: Date?
  /// The grace after a choice or a feeder's first pictures, while markers on the screen are taken for ones going off.
  public var goneBy: Date
  /// Pictures in a row with the analyzer's markers on them.
  public var markersSeen: Int

  public init(
    markersChosen: Bool, fed: Bool, feederSays: String?, offUntil: Date?, goneBy: Date, markersSeen: Int
  ) {
    self.markersChosen = markersChosen
    self.fed = fed
    self.feederSays = feederSays
    self.offUntil = offUntil
    self.goneBy = goneBy
    self.markersSeen = markersSeen
  }

  /// How long past the grace a following feeder's "off" is waited for at most.
  public static let longest: TimeInterval = 10

  /// Whether a new status begins a grace (`goneBy` a few seconds on): a feeder's pictures starting, or a feeder that
  /// follows the choice saying "on" again (it starts over after it lends the analyzer, to this app or another program,
  /// its markers on until it reads the choice). `wasFed` and `said` are the status before, `fed` and `says` the new one.
  public static func graceBegins(wasFed: Bool, said: String?, fed: Bool, says: String?) -> Bool {
    fed && (!wasFed || (says == "on" && said != "on"))
  }

  public func peaksWait(now: Date) -> Bool {
    guard !markersChosen else { return false }
    // A feeder that follows the choice: until it says its markers are off.
    if fed, let said = feederSays {
      return said != "off" && now < (offUntil ?? goneBy.addingTimeInterval(Self.longest))
    }
    // The app's own command (over USB, or the analyzer lent to it): until it's done.
    if let until = offUntil, now < until { return true }
    // A feeder that says nothing of the markers but lends the analyzer: while its markers show, within the grace.
    return fed && feederSays == nil && markersSeen > 0 && now < goneBy
  }
}
