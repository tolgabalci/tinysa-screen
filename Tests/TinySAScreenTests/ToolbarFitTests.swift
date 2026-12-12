import TinySAKit
import XCTest

@testable import TinySAScreen

/// The title bar's steps as the window narrows, in the order asked for: Clear Peaks says Clear, Max Decay says Decay,
/// the Trace buttons say T1 to T4, then one Traces button, no title, then the buttons show their pictures alone one at
/// a time (Reset, Max Decay, Waterfall, Clear, Band, Replay, Record, Traces, Peaks), the Last recording link saying GIF
/// before Record's words go, and at the narrowest narrower gaps and snug outlines. The widths each step takes are checked on the real title bar by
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

  func testTheButtonsGiveUpTheirWordsOneAtATimeInTheOrderAsked() {
    let order: [Fit.Worded] = [.reset, .decay, .waterfall, .clear, .band, .replay, .record, .traces, .peaks]
    var alone: [Fit.Worded] = []
    for fit in Fit.allCases {
      let now = Fit.Worded.allCases.filter { fit.pictureAlone($0) }
      XCTAssertTrue(now.count == alone.count || now.count == alone.count + 1, "\(fit): one more at most")
      XCTAssertEqual(now, Array(order.prefix(now.count)), "\(fit): in the order asked")
      alone = now
    }
    XCTAssertEqual(alone, order, "every one at the narrowest")
    XCTAssertEqual(
      Fit.allCases.filter { $0 > .noTitle && $0 <= .picturePeaks }.count, 11,
      "nine buttons, the link's words and its wide picture, a step each")
    XCTAssertFalse(Fit.noTitle.pictureAlone(.reset), "the title goes before any button's words")
    // Last recording's picture is three to one while every button has its words and the title is gone, and
    // narrows before the first button gives its words up.
    XCTAssertTrue(Fit.noTitle.linkWide)
    XCTAssertFalse(Fit.narrowLink.linkWide)
    XCTAssertFalse(Fit.narrowLink.pictureAlone(.reset), "the picture narrows before Reset loses its word")
    XCTAssertEqual(Fit.narrowLink.rawValue, Fit.noTitle.rawValue + 1)
    XCTAssertEqual(Fit.pictureReset.rawValue, Fit.narrowLink.rawValue + 1)
    XCTAssertFalse(Fit.snugPictures.linkWide)
    XCTAssertTrue(Fit.pictureReset.pictureAlone(.reset))
    XCTAssertFalse(Fit.pictureReset.pictureAlone(.decay))
    XCTAssertTrue(Fit.pictureDecay.pictureAlone(.decay), "Max Decay's words go right after Reset's")
    XCTAssertFalse(Fit.pictureDecay.pictureAlone(.waterfall))
    XCTAssertTrue(Fit.pictureWaterfall.pictureAlone(.waterfall), "Waterfall's right after Max Decay's")
    XCTAssertFalse(Fit.pictureWaterfall.pictureAlone(.clear))
    XCTAssertFalse(Fit.pictureReplay.linkShort)
    XCTAssertTrue(Fit.shortLink.linkShort)
    XCTAssertFalse(Fit.shortLink.pictureAlone(.record), "the link says GIF before Record shows its picture alone")
    XCTAssertTrue(Fit.pictureRecord.pictureAlone(.record))
    XCTAssertFalse(Fit.pictureRecord.pictureAlone(.traces))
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
