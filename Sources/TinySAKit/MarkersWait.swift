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
    /// A menu closed and the panel not read since (`MeasureWatch.mayBeMeasure`): they may be a measurement's.
    public var mayBeMeasure: Bool

    public init(
      shown: Bool, programHolds: Bool = false, peaksChosen: Bool = true, goingOff: Bool = false,
      launchCheckOpen: Bool = false, fed: Bool = false, feederSays: String? = nil, goneBy: Date = .distantPast,
      mayBeMeasure: Bool = false
    ) {
      self.shown = shown
      self.programHolds = programHolds
      self.peaksChosen = peaksChosen
      self.goingOff = goingOff
      self.launchCheckOpen = launchCheckOpen
      self.fed = fed
      self.feederSays = feederSays
      self.goneBy = goneBy
      self.mayBeMeasure = mayBeMeasure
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
    return pictures >= 2 && graceOver && !picture.mayBeMeasure ? .own : .counted
  }
}

/// The pictures in a row that show none of the analyzer's markers while they're what's chosen (Peaks › tinySA
/// Markers): deleted at the analyzer (MARKER › MODIFY MARKERS › DELETE), say. After two, the analyzer is asked which
/// are on (`marker`, which cuts no sweep), and with none, or with the app's own on its Trace 3 turned off (markers on a
/// hidden trace aren't drawn), the Peaks menu goes back to what it was before them. The mirror of `MarkersSeen`, and
/// as narrow as the pictures allow: only the graph shown whole (no menu or keypad over it, not zero span nor another
/// mode), over USB, the app in charge of the analyzer, its own marker commands done a moment ago. Markers deleted one
/// at a time show until the last one goes, and a picture with any starts the count over.
public struct MarkersGone: Equatable, Sendable {
  /// What a picture is judged with.
  public struct Picture: Equatable, Sendable {
    /// The picture shows the analyzer's markers on its graph (beside a menu too).
    public var shown: Bool
    /// The graph shown whole: no menu, keypad or other screen over it, a sweep of a span (not zero span) in the
    /// spectrum analyzer (not another mode).
    public var graphWhole: Bool
    /// The analyzer's own markers are what's chosen (Peaks › tinySA Markers).
    public var markersChosen: Bool
    /// The app is in charge of the analyzer: a tinySA Ultra live over USB (no feeder, no NanoVNA), no program holding
    /// it or at work in a session, no set-up, check at launch or span change under way.
    public var inCharge: Bool
    /// The app's own marker commands are on their way or were sent a moment ago (turned on, placed again, their held
    /// trace started over), or markers are going off: the next sweep draws them as they are.
    public var settling: Bool

    public init(
      shown: Bool, graphWhole: Bool = true, markersChosen: Bool = true, inCharge: Bool = true, settling: Bool = false
    ) {
      self.shown = shown
      self.graphWhole = graphWhole
      self.markersChosen = markersChosen
      self.inCharge = inCharge
      self.settling = settling
    }
  }

  /// What a picture came to.
  public enum Verdict: Equatable, Sendable {
    /// Not counted (another screen, the app not in charge, markers settling), and the count starts over.
    case passedOver
    /// Counted: markers on it, or the first with none.
    case counted
    /// The second in a row with none: ask the analyzer (`asks` names the question).
    case ask
  }

  /// What the analyzer's answer to `marker` (and `trace`, for the app's markers on its Trace 3) comes to.
  public enum Answer: Equatable, Sendable {
    /// No marker on: the Peaks menu goes back.
    case noneOn
    /// The app's markers are on, but its Trace 3, which they hold their peaks on, is off: none is drawn, so the menu
    /// goes back all the same (showing the app's peaks beats showing nothing).
    case hidden
    /// Markers are on (drawn where the picture can't tell them, or on a trace of the person's turned off): the menu
    /// stays, and the count waits.
    case stillOn
    /// No answer, or not the analyzer's: the menu stays, and the count waits.
    case unknown
  }

  /// How long a moment after the app's own marker commands is: the next sweep draws the markers as they left them.
  public static let settle: TimeInterval = 4
  /// How long the count waits after an answer that leaves the menu as it is, unless a picture shows markers sooner:
  /// the analyzer isn't asked over and over while its markers are on where no picture shows them.
  public static let waitAfterAnswer: TimeInterval = 60

  /// Pictures in a row with no markers on the graph shown whole.
  public private(set) var pictures = 0
  /// The latest question to the analyzer, by number, while its answer is awaited.
  public private(set) var asking: Int?
  /// Counts the questions: a late answer to one that a picture or a choice has made moot is passed over.
  public private(set) var asks = 0
  /// Until when nothing is counted, after an answer that left the menu as it is.
  public private(set) var waitsUntil: Date?

  public init() {}

  /// A choice made, a switch made, markers seen: the count, and any question, start over.
  public mutating func startOver() {
    pictures = 0
    asking = nil
    waitsUntil = nil
  }

  public mutating func count(_ picture: Picture, now: Date) -> Verdict {
    guard picture.markersChosen, picture.inCharge, !picture.settling else {
      pictures = 0
      asking = nil
      return .passedOver
    }
    // Markers on it: none are gone. A wait after an answer ends here too: what the analyzer said is out of date.
    if picture.shown {
      startOver()
      return .counted
    }
    // A menu or keypad may hide markers, and another screen has none to show: nothing told, and two more needed.
    guard picture.graphWhole else {
      pictures = 0
      asking = nil
      return .passedOver
    }
    if asking != nil { return .counted }  // asked already: its answer comes
    if let until = waitsUntil, now < until { return .passedOver }
    waitsUntil = nil
    pictures += 1
    guard pictures >= 2 else { return .counted }
    pictures = 0
    asks += 1
    asking = asks
    return .ask
  }

  /// Whether the answer to question `ask` is still wanted: nothing has made it moot since.
  public func wants(_ ask: Int) -> Bool { asking == ask }

  /// The analyzer's answer to question `ask` that leaves the menu as it is: the count waits a while, unless a picture
  /// shows markers sooner.
  public mutating func stays(_ ask: Int, now: Date) {
    guard asking == ask else { return }
    asking = nil
    pictures = 0
    waitsUntil = now.addingTimeInterval(Self.waitAfterAnswer)
  }

  /// The markers a `marker` reply lists as on ("1 449 22 5.60e+01", a line each: number, point, Hz, level), none for
  /// an empty one; nil for a reply with any other line in it (a refusal, a usage: not the analyzer's list).
  public static func listed(_ reply: String) -> [Int]? {
    var on: [Int] = []
    for line in reply.split(whereSeparator: \.isNewline) {
      let words = line.split(whereSeparator: \.isWhitespace)
      guard !words.isEmpty else { continue }
      guard words.count >= 4, let n = Int(words[0]), (1...AnalyzerMarkers.count).contains(n) else { return nil }
      on.append(n)
    }
    return on
  }

  /// What the replies to `marker`, and to `trace` when the app's markers hold their peaks on its trace `held`
  /// (Trace 2, or Trace 3 from before 1.7.0; `trace` nil otherwise), come to. A `trace` reply lists every trace on,
  /// Trace 1 always among them (tinySA Screen keeps it live): one without it isn't taken for the held trace off.
  public static func answer(marker: String, trace: String?, held: Int = AnalyzerMarkers.holdTrace) -> Answer {
    guard let on = listed(marker) else { return .unknown }
    guard !on.isEmpty else { return .noneOn }
    guard let trace else { return .stillOn }
    guard AnalyzerMarkers.traceOn(1, in: trace) else { return .unknown }
    return AnalyzerMarkers.traceOn(held, in: trace) ? .stillOn : .hidden
  }

  /// What the window says as the Peaks menu goes back: `hidden`, the markers' held trace (`held`) was off; `peaksBack`,
  /// the window's peaks are what was chosen before (else None).
  public static func note(hidden: Bool, peaksBack: Bool, held: Int = AnalyzerMarkers.holdTrace) -> String {
    let what = hidden ? "The tinySA's markers don't show with Trace \(held) off" : "The tinySA's markers are off"
    return peaksBack
      ? "\(what), so Peak hold is back on. To choose the markers again, use the Peaks menu."
      : "\(what), so Peaks is back to None. To show peaks, use the Peaks menu."
  }
}
