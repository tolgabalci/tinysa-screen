import Foundation

/// Whether tinySA Screen's own peaks wait (not drawn in the window, screenshots or GIFs, the list left as it is) while
/// the analyzer's markers show or are going off, so the two never show together. Its peaks are what's chosen; the
/// markers are on the latest picture, or were asked off, by a feeder that follows the window's choice (`FeedMarkers`)
/// or by the app's own command (over USB, or through a lend), and aren't known off yet. Never for long without markers
/// to see: a word late or lost doesn't hold the peaks back for good.
public struct MarkersWait: Equatable, Sendable {
  /// The analyzer's own markers are what's chosen (Peaks › tinySA Markers): nothing waits.
  public var markersChosen: Bool
  /// The latest picture shows the analyzer's markers (where they count: the app can turn them off, or a feeder that
  /// follows the choice does).
  public var markersShown: Bool
  /// A feeding program's pictures (not the analyzer's own, over USB here: through a lend to the app, say).
  public var fed: Bool
  /// What a feeder that follows the choice says it did ("on", "off"); nil from one that doesn't, or with none.
  public var feederSays: String?
  /// Until when the app waits for the markers it asked off (its own command, or a following feeder's "off", through a
  /// lend too); nil once they're known off.
  public var offUntil: Date?
  /// The grace after a choice or a feeder's first pictures, while markers on the screen are taken for ones going off.
  public var goneBy: Date

  public init(
    markersChosen: Bool, markersShown: Bool, fed: Bool, feederSays: String?, offUntil: Date?, goneBy: Date
  ) {
    self.markersChosen = markersChosen
    self.markersShown = markersShown
    self.fed = fed
    self.feederSays = feederSays
    self.offUntil = offUntil
    self.goneBy = goneBy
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
    // The analyzer's markers on the screen: the peaks step aside at once (the Peaks menu takes them for the analyzer's
    // after two pictures, past any grace), so the two never show together.
    if markersShown { return true }
    // A feeder that follows the choice: until it says its markers are off.
    if fed, let said = feederSays {
      return said != "off" && now < (offUntil ?? goneBy.addingTimeInterval(Self.longest))
    }
    // The app's own command (over USB, or the analyzer lent to it), or a following feeder's "off" through a lend:
    // until it's done.
    if let until = offUntil, now < until { return true }
    return false
  }
}

/// The pictures in a row that show the analyzer's markers while tinySA Screen's own peaks are chosen. After two, the
/// markers are taken for ones turned on at the analyzer, and the Peaks menu switches to them. Markers on their way off,
/// a program's own, and ones the check at launch is still asking about are never counted.
public struct MarkersSeen: Equatable, Sendable {
  /// What a picture is judged with.
  public struct Picture: Equatable, Sendable {
    /// The picture shows the analyzer's markers on its graph.
    public var shown: Bool
    /// A program holds the analyzer and places markers of its own.
    public var programHolds: Bool
    /// tinySA Screen's own peaks are what's chosen (Peak hold on, tinySA Markers not).
    public var peaksChosen: Bool
    /// Markers the app waits for to go off, still means to turn off, or that its own set-up turns on for a moment.
    public var goingOff: Bool
    /// The check at launch is under way: the set-up is being read, or its question is open and not answered yet. A
    /// tinySA at its defaults shows marker 1, which Set Up turns off, so Peak hold stays chosen until the answer.
    public var launchCheckOpen: Bool
    /// A feeding program's pictures, and what a feeder that follows the window's choice says it did ("on", "off").
    public var fed: Bool
    public var feederSays: String?
    /// The grace after a choice or a feeder's first pictures (`MarkersWait.goneBy`).
    public var goneBy: Date

    public init(
      shown: Bool, programHolds: Bool = false, peaksChosen: Bool = true, goingOff: Bool = false,
      launchCheckOpen: Bool = false, fed: Bool = false, feederSays: String? = nil, goneBy: Date = .distantPast
    ) {
      self.shown = shown
      self.programHolds = programHolds
      self.peaksChosen = peaksChosen
      self.goingOff = goingOff
      self.launchCheckOpen = launchCheckOpen
      self.fed = fed
      self.feederSays = feederSays
      self.goneBy = goneBy
    }
  }

  /// What a picture came to.
  public enum Verdict: Equatable, Sendable {
    /// Not counted, and the count starts over.
    case passedOver
    /// Counted, the markers not taken for the person's own yet (or none on the picture).
    case counted
    /// Two pictures or more with markers, past any grace: the person's own, turned on at the analyzer.
    case own
  }

  /// Pictures in a row with the analyzer's markers on its graph.
  public private(set) var pictures = 0

  public init() {}

  public mutating func startOver() { pictures = 0 }

  public mutating func count(_ picture: Picture, now: Date) -> Verdict {
    // A program holding the analyzer places markers of its own, and a count from before a choice never carries over.
    // Markers going off aren't new ones, and neither are the ones the check at launch has yet to ask about.
    guard !picture.programHolds, picture.peaksChosen, !picture.goingOff, !picture.launchCheckOpen else {
      pictures = 0
      return .passedOver
    }
    // Waited for only so long: a feeder still saying "on" well after the grace (its word late, or lost) mustn't let
    // both show together.
    if picture.fed, let said = picture.feederSays, said != "off",
      now < picture.goneBy.addingTimeInterval(MarkersWait.longest)
    {
      pictures = 0
      return .passedOver
    }
    pictures = picture.shown ? pictures + 1 : 0
    // Two pictures or more: markers that came during the grace and stayed count once it's over. A feeder that follows
    // the window's choice and says its markers are off needs no grace: any seen now are new.
    let graceOver = now > picture.goneBy || (picture.fed && picture.feederSays == "off")
    return pictures >= 2 && graceOver ? .own : .counted
  }
}
