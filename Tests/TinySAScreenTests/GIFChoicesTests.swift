import TinySAKit
import XCTest

@testable import TinySAScreen

/// The recording editor's choices are kept for the next GIF once one is saved or copied (the controller keeps them
/// then, never on Cancel): all but the part it keeps.
final class GIFChoicesTests: XCTestCase {
  private var suite = ""
  private var defaults: UserDefaults!

  override func setUpWithError() throws {
    suite = "tinysa-screen-tests-\(UUID().uuidString)"
    defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    Preferences.register(in: defaults)
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suite)
  }

  /// Nothing kept yet: Settings' choices, the GIF at 10× with every frame, its 15 highest peaks held for the entire
  /// recording, whatever the window's hold and number of peaks.
  func testNothingKeptStartsAtTheDefaults() {
    defaults.set(7, forKey: Preferences.Key.peakCount)
    defaults.set(30, forKey: Preferences.Key.peakWindow)
    let choices = GIFChoices.kept(in: defaults)
    XCTAssertEqual(choices.scale, 2)
    XCTAssertEqual(
      [choices.showsDate, choices.showsTime, choices.showsElapsed, choices.showsProgress, choices.showsSpeed],
      [true, true, true, true, true])
    XCTAssertTrue(choices.loops)
    XCTAssertEqual(choices.pauseAtEnd, 3)
    XCTAssertEqual(choices.peaks, .labels)
    XCTAssertTrue(choices.freshPeaks)
    XCTAssertEqual(choices.speed, 10)
    XCTAssertNil(choices.framesPerSecond)
    XCTAssertEqual(choices.holdSeconds, 0, "the entire recording, not the window's hold")
    XCTAssertEqual(choices.peakCount, 15, "not Settings' number")
    XCTAssertTrue(choices.labelsAbove)
    XCTAssertTrue(choices.options(hasPeaks: true).labelsAbove)
    XCTAssertEqual(choices.hold, GIFHold(seconds: 0, fresh: true, count: 15))
  }

  /// The peak hold is on in the window from the start, shown as labels.
  func testThePeakHoldStartsOnAsLabels() {
    XCTAssertTrue(defaults.bool(forKey: Preferences.Key.peakHold))
    XCTAssertEqual(defaults.string(forKey: Preferences.Key.peakDisplay), PeakDisplay.labels.rawValue)
  }

  /// Peaks › tinySA Markers chosen before 1.7.0, which didn't keep what came before it: once the tinySA's markers are
  /// gone, Peaks goes back to the window's peaks. Kept once known: None stays None.
  func testPeaksGoBackToThePeakHoldUnlessNoneWasKept() {
    XCTAssertTrue(defaults.bool(forKey: Preferences.Key.peaksBeforeMarkers))
    defaults.set(false, forKey: Preferences.Key.peaksBeforeMarkers)
    XCTAssertFalse(defaults.bool(forKey: Preferences.Key.peaksBeforeMarkers))
  }

  func testChoicesKeptComeBackAsTheyWere() {
    let chosen = GIFChoices(
      scale: 1, showsDate: false, showsTime: true, showsElapsed: false, showsProgress: true, showsSpeed: false,
      loops: false, pauseAtEnd: 0, peaks: .box, freshPeaks: false, speed: 10, framesPerSecond: 3, holdSeconds: 120,
      peakCount: 12, labelsAbove: false)
    chosen.keep(in: defaults)
    XCTAssertEqual(GIFChoices.kept(in: defaults), chosen)
    XCTAssertFalse(chosen.options(hasPeaks: true).labelsAbove)
    defaults.set(4, forKey: Preferences.Key.peakCount)
    XCTAssertEqual(GIFChoices.kept(in: defaults).peakCount, 12, "the GIF's own, once kept, whatever Settings says")
  }

  /// The entire recording is kept as chosen, like any other hold time.
  func testTheEntireRecordingIsKeptLikeAnyHoldTime() {
    var choices = GIFChoices.kept(in: defaults)
    choices.holdSeconds = 300
    choices.keep(in: defaults)
    XCTAssertEqual(GIFChoices.kept(in: defaults).holdSeconds, 300)
    choices.holdSeconds = 0
    choices.keep(in: defaults)
    XCTAssertEqual(GIFChoices.kept(in: defaults).holdSeconds, 0)
  }

  /// Every frame (Full) is kept as such, and at its own speed a GIF shows every frame whatever is kept.
  func testEveryFrameAndTheOwnSpeed() {
    var choices = GIFChoices.kept(in: defaults)
    choices.speed = 5
    choices.framesPerSecond = nil
    choices.keep(in: defaults)
    XCTAssertNil(GIFChoices.kept(in: defaults).framesPerSecond)
    choices.framesPerSecond = 2
    XCTAssertEqual(choices.effectiveFramesPerSecond, 2)
    XCTAssertEqual(choices.options(hasPeaks: false).framesPerSecond, 2)
    choices.speed = 1
    XCTAssertNil(choices.effectiveFramesPerSecond, "at its own speed, every frame")
  }

  /// What's kept and out of range (an older version's, or set by hand) is brought back within it.
  func testValuesOutOfRangeAreBroughtWithinIt() {
    defaults.set(50.0, forKey: Preferences.Key.gifSpeed)
    defaults.set(15, forKey: Preferences.Key.gifFramesPerSecond)
    defaults.set(77, forKey: Preferences.Key.gifHoldSeconds)
    defaults.set(99, forKey: Preferences.Key.gifPeakCount)
    defaults.set(42, forKey: Preferences.Key.gifPauseAtEnd)
    defaults.set("sideways", forKey: Preferences.Key.gifPeaks)
    let choices = GIFChoices.kept(in: defaults)
    XCTAssertEqual(choices.speed, 20)
    XCTAssertNil(choices.framesPerSecond)
    XCTAssertEqual(choices.holdSeconds, 0, "not one of the choices: the entire recording")
    XCTAssertEqual(choices.peakCount, PeakHold.mostPeaks)
    XCTAssertEqual(choices.pauseAtEnd, 10)
    XCTAssertEqual(choices.peaks, .labels)
  }

  /// Settings › Peaks' heights set by hand: brought within their ranges, and the standard ones for a value that
  /// isn't a number, which `min` and `max` would let through.
  func testPeakHeightsSetByHand() {
    XCTAssertEqual(Preferences.peakRule(in: defaults), .standard)
    defaults.set(0.2, forKey: Preferences.Key.peakMinHeight)
    defaults.set(500.0, forKey: Preferences.Key.peakRelativeHeight)
    XCTAssertEqual(Preferences.peakRule(in: defaults), PeakRule(minimumHeight: 1, relativeHeight: 90))
    defaults.set(Double.nan, forKey: Preferences.Key.peakMinHeight)
    defaults.set(-Double.infinity, forKey: Preferences.Key.peakRelativeHeight)
    XCTAssertEqual(Preferences.peakRule(in: defaults), .standard)
    XCTAssertEqual(GIFChoices.kept(in: defaults).rule, .standard)
  }

  /// Played once (Loop off), the GIF stops on its last frame with END OF RECORDING under it: the pause chosen doesn't
  /// count, nor in how long it plays, and it's kept for when it loops again.
  func testPlayedOnceItStopsOnItsLastFrame() {
    var choices = GIFChoices.kept(in: defaults)
    choices.speed = 1
    choices.pauseAtEnd = 0
    choices.loops = false
    XCTAssertEqual(choices.options(hasPeaks: false).pauseAtEnd, 2, "long enough for END OF RECORDING")
    XCTAssertEqual(choices.playingTime(of: 60), 60)
    choices.speed = 10
    XCTAssertEqual(choices.playingTime(of: 60), 6, accuracy: 0.001)
    choices.pauseAtEnd = 5
    choices.keep(in: defaults)
    XCTAssertEqual(GIFChoices.kept(in: defaults).pauseAtEnd, 5, "the pause chosen kept for when it loops")
    choices.loops = true
    XCTAssertEqual(choices.options(hasPeaks: false).pauseAtEnd, 5)
    XCTAssertEqual(choices.playingTime(of: 60), 11, accuracy: 0.001)
  }

  /// The GIF's look: the peaks drawn only where the recording has them, and as chosen.
  func testThePeaksDrawnWhereTheRecordingHasThem() {
    var choices = GIFChoices.kept(in: defaults)
    XCTAssertNotNil(choices.options(hasPeaks: true).peaks)
    XCTAssertNil(choices.options(hasPeaks: false).peaks)
    choices.peaks = .none
    XCTAssertNil(choices.options(hasPeaks: true).peaks)
  }
}

/// The choices under the picture in a tall window: their columns spread evenly and centered, closer as it narrows.
final class EvenColumnsTests: XCTestCase {
  private let widths: [CGFloat] = [278, 278, 278]

  /// The room left shared alike between the columns and either side.
  func testTheRoomLeftIsSharedAlike() {
    let places = EvenColumns.places(widths, in: 1036, narrowest: 20, widest: 72)
    let gap = (1036 - 834) / 4.0
    XCTAssertEqual(places[0], gap, accuracy: 0.01)
    XCTAssertEqual(places[1] - places[0] - 278, gap, accuracy: 0.01)
    XCTAssertEqual(1036 - (places[2] + 278), gap, accuracy: 0.01, "as much right of them as left")
  }

  /// In a wide window the gaps stop growing, and the columns stay together in the middle.
  func testWideTheyStayTogetherCentered() {
    let places = EvenColumns.places(widths, in: 1600, narrowest: 20, widest: 72)
    XCTAssertEqual(places[1] - places[0] - 278, 72, accuracy: 0.01)
    XCTAssertEqual(places[0], 1600 - (places[2] + 278), accuracy: 0.01, "centered")
  }

  /// Narrow, they come as close as 20 points: their least width, at which `ViewThatFits` goes to two columns.
  func testNarrowTheyComeCloseThenGoToTwo() {
    let least = EvenColumns.least(widths.map { CGSize(width: $0, height: 10) }, narrowest: 20)
    XCTAssertEqual(least, 874)
    let places = EvenColumns.places(widths, in: least, narrowest: 20, widest: 72)
    XCTAssertEqual(places[0], 0, accuracy: 0.01)
    XCTAssertEqual(places[1] - places[0] - 278, 20, accuracy: 0.01)
  }
}
