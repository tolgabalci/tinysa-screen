import TinySAKit
import XCTest

@testable import TinySAScreen

/// The title bar's steps as the window narrows, in the order asked for: Clear Peaks says Clear, Max Decay says Decay,
/// the Trace buttons say T1 to T4, then one Traces button, then the title short ("tinySA Screen" over its version),
/// then Decay and Waterfall show their pictures alone, then Band, then Replay, then the title goes, then the rest one
/// at a time (Reset, Clear, Record, Traces, Peaks), the Last recording link saying GIF before Record's words go, and at
/// the narrowest narrower gaps and snug outlines. The widths each step takes are checked on the real title bar by
/// `AppDelegate.toolbarSweep` (TINYSA_SCREEN_SHOWCASE_TOOLBAR).
@MainActor
final class ToolbarFitTests: XCTestCase {
  typealias Fit = AppDelegate.ToolbarFit

  /// The words shorten first: Clear Peaks to Clear, then right after it Max Decay to Decay, then the Trace buttons.
  func testTheWordsShortenInTheOrderAsked() {
    XCTAssertEqual(Array(Fit.allCases.prefix(5)), [.full, .shortClear, .shortDecay, .shortTraces, .tracesTogether])
    XCTAssertTrue(Fit.shortClear.rawValue + 1 == Fit.shortDecay.rawValue)
    XCTAssertEqual(Fit.shortDecay.pictures, 0, "Decay keeps its words, short")
  }

  /// The steps in the order asked, each button's words going at its own step and the title in between.
  func testTheStepsComeInTheOrderAsked() {
    XCTAssertEqual(
      Fit.allCases,
      [
        .full, .shortClear, .shortDecay, .shortTraces, .tracesTogether, .shortTitle, .narrowLink, .pictureDecay,
        .pictureBand, .pictureReplay, .noTitle, .pictureReset, .pictureClear, .shortLink, .pictureRecord,
        .pictureTraces, .picturePeaks, .narrowGaps, .snugPictures,
      ])
    // The title: whole, then short right after the traces join, then gone after Replay's words.
    XCTAssertEqual(Fit.allCases.filter { $0.title == .full }.last, .tracesTogether)
    XCTAssertEqual(Fit.allCases.filter { $0.title == .short }, [.shortTitle, .narrowLink, .pictureDecay, .pictureBand, .pictureReplay])
    XCTAssertEqual(Fit.allCases.first { $0.title == .none }, .noTitle)
    // Which buttons show their pictures alone at each step, in order.
    func alone(_ fit: Fit) -> [Fit.Worded] { Fit.Worded.allCases.filter { fit.pictureAlone($0) } }
    XCTAssertEqual(alone(.narrowLink), [])
    XCTAssertEqual(alone(.pictureDecay), [.decay, .waterfall], "Decay and Waterfall together")
    XCTAssertEqual(alone(.pictureBand), [.decay, .waterfall, .band])
    XCTAssertEqual(alone(.pictureReplay), [.decay, .waterfall, .band, .replay])
    XCTAssertEqual(alone(.noTitle), alone(.pictureReplay), "the title goes before any other button's words")
    XCTAssertEqual(alone(.pictureReset), alone(.noTitle) + [.reset])
    XCTAssertEqual(alone(.pictureClear), alone(.pictureReset) + [.clear])
    XCTAssertEqual(alone(.shortLink), alone(.pictureClear))
    XCTAssertEqual(alone(.pictureRecord), alone(.shortLink) + [.record])
    XCTAssertEqual(alone(.pictureTraces), alone(.pictureRecord) + [.traces])
    XCTAssertEqual(alone(.picturePeaks), Fit.Worded.allCases, "every one at the narrowest")
    XCTAssertEqual(alone(.snugPictures), Fit.Worded.allCases)
  }

  /// Last recording's picture is three to one until the step before any button gives its words up, and in macOS 26's
  /// look smaller from the step before Record's words go.
  func testLastRecordingsPictureNarrowsBeforeAnyButtonsWords() {
    XCTAssertTrue(Fit.shortTitle.linkWide)
    XCTAssertFalse(Fit.narrowLink.linkWide)
    XCTAssertEqual(Fit.pictureDecay.rawValue, Fit.narrowLink.rawValue + 1)
    XCTAssertFalse(Fit.snugPictures.linkWide)
    XCTAssertFalse(Fit.pictureClear.linkShort)
    XCTAssertTrue(Fit.shortLink.linkShort)
    XCTAssertFalse(Fit.shortLink.pictureAlone(.record), "the link says GIF before Record shows its picture alone")
  }

  /// Instant replay memory and Stop recording after go to 5 minutes once, whatever they were (Nothing too), and a choice made
  /// after that stays.
  func testRecordingsAreFiveMinutesOnceOnTheFirstRun() throws {
    let suite = "tinysa-screen-tests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(false, forKey: Preferences.Key.keepRecent)
    defaults.set(60, forKey: Preferences.Key.keepRecentSeconds)
    defaults.set(120, forKey: Preferences.Key.recordLongest)
    Preferences.useFiveMinutes(in: defaults)
    XCTAssertTrue(defaults.bool(forKey: Preferences.Key.keepRecent))
    XCTAssertEqual(defaults.integer(forKey: Preferences.Key.keepRecentSeconds), 300)
    XCTAssertEqual(defaults.integer(forKey: Preferences.Key.recordLongest), 300)
    defaults.set(600, forKey: Preferences.Key.keepRecentSeconds)
    defaults.set(60, forKey: Preferences.Key.recordLongest)
    Preferences.useFiveMinutes(in: defaults)
    XCTAssertEqual(defaults.integer(forKey: Preferences.Key.keepRecentSeconds), 600, "the choice after it stays")
    XCTAssertEqual(defaults.integer(forKey: Preferences.Key.recordLongest), 60)
  }

  /// Settings offers 10 minutes for both, and keeps that much.
  func testTenMinutesAreOffered() {
    XCTAssertEqual(SettingsView.keptChoices.last, 600)
    XCTAssertEqual(SettingsView.longestChoices.last, 600)
    XCTAssertEqual(FrameRecorder.longestAllowed, 600)
  }
}
