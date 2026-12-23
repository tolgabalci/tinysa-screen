import AppKit
import TinySAKit
import XCTest

@testable import TinySAScreen

/// The title bar's steps as the window narrows, in the order asked for: Clear Peaks says Clear, Max Decay says Decay,
/// the Trace buttons say T1 to T4, then the title short ("tinySA Screen" over its version), then one Traces button,
/// then Decay and Waterfall show their pictures alone, then Band, then Replay, then the title goes, then the rest one
/// at a time (Reset, Clear, Record, Traces, Peaks), the Last recording link saying GIF before Record's words go, and at
/// the narrowest narrower gaps and snug outlines. The widths each step takes are checked on the real title bar by
/// `AppDelegate.toolbarSweep` (TINYSA_SCREEN_SHOWCASE_TOOLBAR).
@MainActor
final class ToolbarFitTests: XCTestCase {
  typealias Fit = AppDelegate.ToolbarFit

  /// The words shorten first: Clear Peaks to Clear, then right after it Max Decay to Decay, then the Trace buttons, and
  /// the title shortens before the traces join: each trace in sight matters more than the title.
  func testTheWordsShortenInTheOrderAsked() {
    XCTAssertEqual(
      Array(Fit.allCases.prefix(6)), [.full, .shortClear, .shortDecay, .shortTraces, .shortTitle, .tracesTogether])
    XCTAssertTrue(Fit.shortClear.rawValue + 1 == Fit.shortDecay.rawValue)
    XCTAssertEqual(Fit.shortDecay.pictures, 0, "Decay keeps its words, short")
  }

  /// The steps in the order asked, each button's words going at its own step and the title in between.
  func testTheStepsComeInTheOrderAsked() {
    XCTAssertEqual(
      Fit.allCases,
      [
        .full, .shortClear, .shortDecay, .shortTraces, .shortTitle, .tracesTogether, .narrowLink, .pictureDecay,
        .pictureBand, .pictureReplay, .noTitle, .pictureReset, .pictureClear, .shortLink, .pictureRecord,
        .pictureTraces, .picturePeaks, .narrowGaps, .snugPictures,
      ])
    // The title: whole until the Trace buttons say T1 to T4, short before they join, gone after Replay's words.
    XCTAssertEqual(Fit.allCases.filter { $0.title == .full }.last, .shortTraces)
    XCTAssertEqual(
      Fit.allCases.filter { $0.title == .short },
      [.shortTitle, .tracesTogether, .narrowLink, .pictureDecay, .pictureBand, .pictureReplay])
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

  /// The window's title is the toolbar's first item, as wide as its words: in full the title over the tagline, short the
  /// name over the version (or over what other programs do with the tinySA), much narrower, so the short title saves
  /// room. It's the title bar's to drag and double-click: no press of its own.
  func testTheTitleItemIsAsWideAsItsWords() {
    let title = WindowTitleView()
    title.words = ("\(Edition.name) v1.8.0", TitleBar.tagline)
    XCTAssertEqual(title.shown(.full).title, "\(Edition.name) v1.8.0")
    XCTAssertEqual(title.shown(.full).subtitle, TitleBar.tagline)
    XCTAssertEqual(title.shown(.short).title, Edition.name)
    XCTAssertEqual(title.shown(.short).subtitle, "v1.8.0")
    func width(_ text: String, _ font: NSFont) -> CGFloat {
      (text as NSString).size(withAttributes: [.font: font]).width
    }
    // Each its widest line and the room after it: the tagline in full, the name short.
    XCTAssertEqual(
      title.width(.full), width(TitleBar.tagline, WindowTitleView.subtitleFont).rounded(.up) + 2 + WindowTitleView.before + WindowTitleView.after)
    XCTAssertEqual(
      title.width(.short), width(Edition.name, WindowTitleView.titleFont).rounded(.up) + 2 + WindowTitleView.before + WindowTitleView.after)
    XCTAssertGreaterThan(title.width(.full) - title.width(.short), 80, "the short title saves room")
    title.form = .short
    title.layoutSubtreeIfNeeded()
    XCTAssertEqual(title.fittingSize.width, title.width(.short))
    // Programs recording: their names stay under the short title, which is as wide as they are then.
    title.words = ("\(Edition.name) v1.8.0", TitleBar.subtitle(recordingFor: ["sweep-logger.py"]))
    XCTAssertEqual(title.shown(.short).subtitle, "Recording for sweep-logger.py")
    XCTAssertEqual(
      title.width(.short),
      width("Recording for sweep-logger.py", WindowTitleView.subtitleFont).rounded(.up) + 2 + WindowTitleView.before + WindowTitleView.after)
    // The title bar's: a drag moves the window, and the words never take a press.
    XCTAssertTrue(title.mouseDownCanMoveWindow)
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 40))
    host.addSubview(title)
    title.frame = NSRect(x: 10, y: 5, width: title.width(.short), height: 30)
    XCTAssertTrue(title.hitTest(NSPoint(x: 20, y: 20)) === title)
    XCTAssertNil(title.hitTest(NSPoint(x: 300, y: 20)))
    XCTAssertFalse(title.isAccessibilityElement(), "the window's own title names it")
  }

  /// The title item is first in the toolbar while it shows, in both looks, before the room that pushes the buttons
  /// along.
  func testTheTitleItemComesFirst() {
    for glass in [false, true] {
      XCTAssertEqual(
        Array(ToolbarPlan.items(glass: glass, showing: [.windowTitle]).prefix(2)), [.windowTitle, .flexibleSpace])
      XCTAssertEqual(ToolbarPlan.items(glass: glass).first, .flexibleSpace, "no title item once the title goes")
    }
    XCTAssertTrue(ToolbarPlan.allowed.contains(.windowTitle))
  }

  /// Last recording's picture is three to one until the step before any button gives its words up, and in macOS 26's
  /// look smaller from the step before Record's words go.
  func testLastRecordingsPictureNarrowsBeforeAnyButtonsWords() {
    XCTAssertTrue(Fit.tracesTogether.linkWide)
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
