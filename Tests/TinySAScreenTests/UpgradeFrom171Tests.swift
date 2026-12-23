import AppKit
import TinySAKit
import XCTest

@testable import TinySAScreen

/// Someone on 1.7.1 (or older) who installs this version: the settings 1.7.1 wrote are all there is, and what the app
/// does as it starts (`Preferences.register`, `useFiveMinutes`, `useFifteenPeaks`, `moveListToSideList`) must give
/// every setting new since then its default, keep every choice made in 1.7.1 but Number of peaks, which goes to 15
/// once, make each documented move once, and write nothing of the trial builds' settings. Then a guard: every setting the app keeps has a registered default or is read with
/// one of its own.
@MainActor
final class UpgradeFrom171Tests: XCTestCase {
  // MARK: What 1.7.1 wrote

  /// Every setting 1.7.1 kept (59b11af's `Preferences.Key`), and the recommended set-up's items it had.
  static let keys171 = [
    "controlEnabled", "keepRecent", "keepRecentSeconds", "recordLeadIn", "recordLongest", "gifShowsDate",
    "gifShowsTime", "gifShowsElapsed", "gifShowsProgress", "gifShowsSpeed", "gifLoops", "gifPauseAtEnd", "gifScale",
    "savedBands", "bandList", "analyzerMarkers", "markersHoldTrace", "markersHeldOn", "peaksBeforeMarkers",
    "decayChoice", "checkSetupAtLaunch", "lastAnalyzerName", "refLevelHold", "referenceHeld", "peakTimes24",
    "inkSeconds", "floatOnTop", "peakHold", "peakWindow", "peakCount", "peakMinHeight", "peakRelativeHeight",
    "peakColor", "peakDisplay", "peakListOrder", "peakLabelColor", "screenshotPeaks", "gifPeaks", "gifFreshPeaks",
    "gifSpeed", "gifFramesPerSecond", "gifHoldSeconds", "gifPeakCount", "saveFolderBookmark", "saveFolderPath",
    "editorWidth", "editorHeight", "fiveMinutesSet",
  ]
  static let setup171 = [
    "trace1", "trace2", "trace3", "trace4", "waterfall", "measure", "markers", "sweeping", "analyzer", "dBm", "span",
    "reference", "attenuation", "multiBand",
  ].map { "setup.\($0)" }

  /// What only the trial builds before this version wrote, and what Theme replaced. None of them is ever written now:
  /// they're read once, where found, and taken away.
  static let trialKeys = [
    "peakSoundVolume", "peakSoundKind", "sonarType", "peakLeaveVolume", "peakSonarEvened", "liquidGlass",
    "appearance",
  ]

  /// A 1.7.1 user who never opened Settings: what 1.7.1 wrote as it first started (`useFiveMinutes`), no more.
  static let untouched171: [String: Any] = [
    "fiveMinutesSet": true, "keepRecent": true, "keepRecentSeconds": 300, "recordLongest": 300,
  ]

  /// A 1.7.1 user who changed every setting from its default, Peaks › List among them.
  static let changed171: [String: Any] = {
    var all: [String: Any] = [
      "controlEnabled": false, "keepRecent": false, "keepRecentSeconds": 600, "recordLeadIn": 10, "recordLongest": 600,
      "gifShowsDate": false, "gifShowsTime": false, "gifShowsElapsed": false, "gifShowsProgress": false,
      "gifShowsSpeed": false, "gifLoops": false, "gifPauseAtEnd": 0, "gifScale": 1,
      "savedBands": Data("[]".utf8), "bandList": Data("{}".utf8),
      "analyzerMarkers": true, "markersHoldTrace": true, "markersHeldOn": 2, "peaksBeforeMarkers": false,
      "decayChoice": ["hidden": true, "peaks": "labels", "underAMinute": false],
      "checkSetupAtLaunch": false, "lastAnalyzerName": "tinySA ULTRA+ ZS406 · v1.4-345", "refLevelHold": 0,
      "referenceHeld": -10.0, "peakTimes24": true, "inkSeconds": 10, "floatOnTop": true, "peakHold": false,
      "peakWindow": 300, "peakCount": 8, "peakMinHeight": 12, "peakRelativeHeight": 40, "peakColor": "green",
      "peakDisplay": "list", "peakListOrder": "level", "peakLabelColor": "red", "screenshotPeaks": false,
      "gifPeaks": "box", "gifFreshPeaks": false, "gifSpeed": 4, "gifFramesPerSecond": 10, "gifHoldSeconds": 30,
      "gifPeakCount": 3, "saveFolderBookmark": Data([1, 2, 3]), "saveFolderPath": "/Users/name/Recordings",
      "editorWidth": 900.0, "editorHeight": 600.0, "fiveMinutesSet": true,
    ]
    for key in setup171 { all[key] = false }
    return all
  }()

  // MARK: The run's store, as 1.7.1 left it

  /// Every key the app keeps now, from `Preferences.Key` as its source has it, with the set-up's items.
  static func keys180() throws -> [String] {
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appendingPathComponent("Sources/TinySAScreen/Preferences.swift")
    let text = try String(contentsOf: source, encoding: .utf8)
    guard let start = text.range(of: "  enum Key {\n"), let end = text.range(of: "\n  }\n", range: start.upperBound..<text.endIndex)
    else { throw XCTSkip("no enum Key in Preferences.swift") }
    let body = text[start.upperBound..<end.lowerBound]
    let pattern = try NSRegularExpression(pattern: #"static let \w+ = "([^"]+)""#)
    let found = pattern.matches(in: String(body), range: NSRange(body.startIndex..., in: body)).map {
      String(body[Range($0.range(at: 1), in: body)!])
    }
    return found + AnalyzerSetup.Item.allCases.map(Preferences.Key.setup)
  }

  /// Runs `body` with the run's own settings (`Preferences.defaults`, which every accessor reads) holding `stored`
  /// alone of the app's keys, and puts back what was there after.
  private func with(_ stored: [String: Any], _ body: () throws -> Void) throws {
    let defaults = Preferences.defaults
    let every = Set(try Self.keys180() + Self.keys171 + Self.setup171 + Self.trialKeys)
    let kept = Dictionary(uniqueKeysWithValues: every.map { ($0, defaults.object(forKey: $0)) })
    defer {
      for key in every {
        defaults.removeObject(forKey: key)
        if let value = kept[key] ?? nil, !(defaults.object(forKey: key) as AnyObject).isEqual(value) {
          defaults.set(value, forKey: key)
        }
      }
    }
    for key in every { defaults.removeObject(forKey: key) }
    for (key, value) in stored { defaults.set(value, forKey: key) }
    try body()
  }

  /// What the app does with its settings as it starts (`applicationDidFinishLaunching`).
  private func launch() {
    Preferences.register()
    Preferences.useFiveMinutes()
    Preferences.useFifteenPeaks()
    Preferences.moveListToSideList()
  }

  /// A store that says which keys were written.
  private final class Written: UserDefaults {
    var keys: Set<String> = []
    override func set(_ value: Any?, forKey key: String) {
      keys.insert(key)
      super.set(value, forKey: key)
    }
    override func removeObject(forKey key: String) {
      keys.insert(key)
      super.removeObject(forKey: key)
    }
  }

  /// What the launch writes into a store holding `stored`.
  private func writes(launching stored: [String: Any]) throws -> Set<String> {
    let name = NSTemporaryDirectory() + "upgrade-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(Written(suiteName: name))
    defer { try? FileManager.default.removeItem(atPath: name + ".plist") }
    for (key, value) in stored { defaults.set(value, forKey: key) }
    defaults.keys = []
    Preferences.register(in: defaults)
    Preferences.useFiveMinutes(in: defaults)
    Preferences.useFifteenPeaks(in: defaults)
    Preferences.moveListToSideList(in: defaults)
    return defaults.keys
  }

  // MARK: The tests

  /// A 1.7.1 user who never opened Settings, and one from before 1.6 with nothing kept: every setting new since 1.7.1
  /// reads its default, and the label colour, whose default changed, is the theme colour.
  func testANewSettingReadsItsDefaultAfterAnUpgrade() throws {
    for (name, stored) in [("1.7.1 untouched", Self.untouched171), ("nothing kept", [:])] {
      try with(stored) {
        launch()
        // Appearance: the theme a new user gets, Liquid Glass where it can be had, and the Mac's theme colour.
        XCTAssertEqual(Preferences.theme(in: Preferences.defaults, glassOffered: true), .glass, name)
        XCTAssertEqual(Preferences.theme(in: Preferences.defaults, glassOffered: false), .auto, name)
        XCTAssertEqual(Preferences.themeColor, .macOS, name)
        // Peak sounds: on, the sonar's ping and return, at their starting steps.
        XCTAssertTrue(Preferences.peakSounds, name)
        XCTAssertEqual(Preferences.peakEnterSound, Preferences.defaultPeakEnterSound, name)
        XCTAssertEqual(Preferences.peakLeaveSound, Preferences.defaultPeakLeaveSound, name)
        XCTAssertEqual(Preferences.enterVolume, PeakSoundLevel.enter, name)
        XCTAssertEqual(Preferences.leaveVolume, PeakSoundLevel.leave, name)
        // Peaks: 15 in the window and the GIF editor.
        XCTAssertEqual(Preferences.peakCount, 15, name)
        XCTAssertEqual(GIFChoices.kept().peakCount, 15, name)
        XCTAssertFalse(Preferences.lineAtPeakMinimum, name)
        XCTAssertTrue(Preferences.allowLabelOverflow, name)
        XCTAssertTrue(GIFChoices.kept().labelsAbove, name)
        XCTAssertTrue(Preferences.programPeaks.labelsAbove, name)
        XCTAssertFalse(Preferences.customLabelsNeedCommand, name)
        XCTAssertEqual(Preferences.peakLabelColor, .accent, "\(name): 1.7.1's orange was a default, not a choice")
        XCTAssertEqual(Preferences.peakDisplay, .labels, name)
        XCTAssertFalse(Preferences.sideList, name)
        XCTAssertEqual(Preferences.sideListTextSize, .medium, name)
        XCTAssertFalse(Preferences.peakListReversed, name)
        XCTAssertNil(Preferences.lastRecording, name)
        // Recommended Setup: every item, the new Points too, and both holds following Instant replay memory.
        XCTAssertEqual(Preferences.setupItems, Set(AnalyzerSetup.Item.allCases), name)
        XCTAssertTrue(Preferences.checkSetupAtLaunch, name)
        XCTAssertEqual(Preferences.attenuationHoldSeconds, 300, "\(name): Instant replay memory's 5 minutes")
        XCTAssertEqual(Preferences.refLevelHoldSeconds, 300, name)
        XCTAssertNil(Preferences.attenuationHeld, name)
        // Recording, as 1.6.0 set it.
        XCTAssertEqual(Preferences.keptSeconds, 300, name)
        XCTAssertEqual(Preferences.recordLongest, 300, name)
        // Nothing of the trial builds', and no theme written: the theme stays the one a new user gets.
        for key in Self.trialKeys + [Preferences.Key.theme] {
          XCTAssertNil(Preferences.defaults.object(forKey: key), "\(name): \(key)")
        }
      }
      let written = try writes(launching: stored)
      XCTAssertEqual(
        written, (stored.isEmpty ? Set(Self.untouched171.keys) : []).union(Self.fifteenPeaks),
        "\(name): the launch writes nothing but 1.6.0's five minutes and 1.8.0's 15 peaks, once each")
    }
  }

  /// What `useFifteenPeaks` writes, the first time, off tinySA Markers.
  static let fifteenPeaks: Set<String> = [
    Preferences.Key.peakCount, Preferences.Key.gifPeakCount, Preferences.Key.fifteenPeaksSet,
  ]

  /// Number of peaks goes to 15 in the window and the GIF editor the first time 1.8.0 runs, whatever it was, and never
  /// again: a number chosen after is kept. On tinySA Markers the window's is left as it is, the GIF editor's still 15.
  func testNumberOfPeaksGoesToFifteenOnce() throws {
    try with([Preferences.Key.peakCount: 5, Preferences.Key.gifPeakCount: 10, "fiveMinutesSet": true]) {
      launch()
      XCTAssertEqual(Preferences.peakCount, 15, "5 before")
      XCTAssertEqual(GIFChoices.kept().peakCount, 15, "10 before")
      XCTAssertTrue(Preferences.defaults.bool(forKey: Preferences.Key.fifteenPeaksSet))
      Preferences.defaults.set(7, forKey: Preferences.Key.peakCount)
      Preferences.defaults.set(4, forKey: Preferences.Key.gifPeakCount)
      launch()
      XCTAssertEqual(Preferences.peakCount, 7, "chosen after: kept")
      XCTAssertEqual(GIFChoices.kept().peakCount, 4, "chosen after: kept")
    }
    try with([Preferences.Key.peakCount: 6, Preferences.Key.gifPeakCount: 10, Preferences.Key.analyzerMarkers: true]) {
      launch()
      XCTAssertEqual(Preferences.peakCount, 6, "tinySA Markers: the markers' number kept")
      XCTAssertEqual(GIFChoices.kept().peakCount, 15, "GIFs show no markers")
      XCTAssertTrue(Preferences.defaults.bool(forKey: Preferences.Key.fifteenPeaksSet), "written either way")
      Preferences.analyzerMarkers = false
      launch()
      XCTAssertEqual(Preferences.peakCount, 6, "once: not again off the markers")
    }
    try with([:]) {
      launch()
      XCTAssertEqual(Preferences.peakCount, 15, "a new user")
      XCTAssertEqual(GIFChoices.kept().peakCount, 15, "a new user")
    }
  }

  /// Turning on tinySA Markers says only 8 are marked for a number chosen over 8, not for the default 15.
  func testOnlyAChosenNumberSaysEightAreMarked() {
    XCTAssertFalse(Preferences.saysOnlyEightMarked(Preferences.defaultPeakCount), "the default: as many as there are")
    XCTAssertTrue(Preferences.saysOnlyEightMarked(12))
    XCTAssertTrue(Preferences.saysOnlyEightMarked(20))
    XCTAssertFalse(Preferences.saysOnlyEightMarked(8))
    XCTAssertFalse(Preferences.saysOnlyEightMarked(5))
  }

  /// A 1.7.1 user who changed everything, Peaks › List among it: every choice is kept, List becomes Labels with the
  /// Side List on, once, and every new setting still has its default. On tinySA Markers, the window's Number of peaks
  /// is kept, and the GIF editor's goes to 15.
  func testA171ChoiceIsKeptAfterAnUpgrade() throws {
    try with(Self.changed171) {
      launch()
      let defaults = Preferences.defaults
      for (key, value) in Self.changed171 where ![Preferences.Key.peakDisplay, Preferences.Key.gifPeakCount].contains(key) {
        XCTAssertTrue((defaults.object(forKey: key) as AnyObject).isEqual(value), "\(key) kept")
      }
      XCTAssertEqual(Preferences.peakLabelColor, .red, "a colour chosen is kept")
      XCTAssertEqual(Preferences.peakColor, .green)
      XCTAssertEqual(Preferences.keptSeconds, 0, "Instant replay memory off, as chosen")
      XCTAssertEqual(Preferences.recordLongest, 600)
      XCTAssertNil(Preferences.refLevelHoldSeconds, "Ref level hold off, as chosen")
      XCTAssertTrue(Preferences.analyzerMarkers)
      XCTAssertEqual(Preferences.markersHeldOn, 2)
      XCTAssertEqual(Preferences.peakListOrder, .level)
      XCTAssertEqual(Preferences.peakCount, 8, "the markers' number, kept")
      XCTAssertEqual(GIFChoices.kept().peakCount, 15)
      // The set-up's items 1.7.1 had are off as chosen; Points, new, is on.
      XCTAssertEqual(Preferences.setupItems, AnalyzerSetup.Item.required.union([.points]))
      // Peaks › List: Labels, with the Side List.
      XCTAssertEqual(Preferences.peakDisplay, .labels)
      XCTAssertTrue(Preferences.sideList)
      // What's new since 1.7.1 has its default all the same.
      XCTAssertTrue(Preferences.peakSounds)
      XCTAssertEqual(Preferences.enterVolume, PeakSoundLevel.enter)
      XCTAssertEqual(Preferences.leaveVolume, PeakSoundLevel.leave)
      XCTAssertEqual(Preferences.peakEnterSound, Preferences.defaultPeakEnterSound)
      XCTAssertFalse(Preferences.lineAtPeakMinimum)
      XCTAssertTrue(Preferences.allowLabelOverflow)
      XCTAssertTrue(GIFChoices.kept().labelsAbove)
      XCTAssertFalse(Preferences.customLabelsNeedCommand)
      XCTAssertEqual(Preferences.sideListTextSize, .medium)
      XCTAssertEqual(Preferences.themeColor, .macOS)
      XCTAssertEqual(Preferences.attenuationHoldSeconds, 300, "Instant replay memory off: 5 minutes")
      for key in Self.trialKeys + [Preferences.Key.theme] { XCTAssertNil(defaults.object(forKey: key), key) }
      // Once: the Side List turned off after, a second launch leaves it off.
      Preferences.sideList = false
      launch()
      XCTAssertFalse(Preferences.sideList, "List moved once")
      XCTAssertEqual(Preferences.peakDisplay, .labels)
      XCTAssertEqual(Preferences.recordLongest, 600, "five minutes put once, in 1.6.0")
    }
    let written = try writes(launching: Self.changed171)
    XCTAssertEqual(
      written,
      [Preferences.Key.peakDisplay, Preferences.Key.sideList, Preferences.Key.gifPeakCount, Preferences.Key.fifteenPeaksSet],
      "the move to the Side List, and the GIF's 15 peaks")
  }

  /// Every key the app keeps has a default registered as it starts, or is read with one of its own (below, each
  /// with what it reads as unset). A key added with neither fails here.
  func testEverySettingHasADefault() throws {
    final class Registered: UserDefaults {
      var keys: Set<String> = []
      override func register(defaults registrationDictionary: [String: Any]) {
        keys.formUnion(registrationDictionary.keys)
        super.register(defaults: registrationDictionary)
      }
    }
    let name = NSTemporaryDirectory() + "upgrade-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(Registered(suiteName: name))
    defer { try? FileManager.default.removeItem(atPath: name + ".plist") }
    Preferences.register(in: defaults)
    /// Read with a default of their own, where unset, as their accessors say.
    let readWithOwn: [String: String] = [
      Preferences.Key.savedBands: "no bands",
      Preferences.Key.bandList: "the built-in bands (BandList.starting)",
      Preferences.Key.analyzerMarkers: "off",
      Preferences.Key.markersHoldTrace: "off",
      Preferences.Key.markersHeldOn: "Trace 3, as before 1.7.0, while markersHoldTrace is on",
      Preferences.Key.decayChoice: "none: the rule decides",
      Preferences.Key.lastAnalyzerName: "none",
      Preferences.Key.referenceHeld: "none",
      Preferences.Key.attenuationHeld: "none",
      Preferences.Key.peakTimes24: "off: the Mac's clock",
      Preferences.Key.customLabelsNeedCommand: "off",
      Preferences.Key.theme: "the theme a new user gets (AppTheme.resolved)",
      Preferences.Key.lastRecording: "none",
      Preferences.Key.liquidGlass: "Theme's former switch, read once by migrateTheme",
      Preferences.Key.appearance: "Theme's former choice, read once by migrateTheme",
      Preferences.Key.sideList: "off",
      Preferences.Key.peakListOrder: "by time",
      Preferences.Key.peakListReversed: "off",
      Preferences.Key.peakSoundVolume: "a trial build's, read once by migrateSounds",
      Preferences.Key.peakSoundKind: "a trial build's, read once by migrateSounds",
      Preferences.Key.sonarType: "a trial build's, read once by migrateSounds",
      Preferences.Key.peakLeaveVolumeBefore: "a trial build's, read once by migrateSounds",
      Preferences.Key.peakSonarEvenedBefore: "a trial build's, read once by migrateSounds",
      Preferences.Key.saveFolderBookmark: "the Desktop",
      Preferences.Key.saveFolderPath: "the Desktop",
      Preferences.Key.editorWidth: "the editor's own size",
      Preferences.Key.editorHeight: "the editor's own size",
      Preferences.Key.fiveMinutesSet: "not yet: useFiveMinutes runs once",
      Preferences.Key.fifteenPeaksSet: "not yet: useFifteenPeaks runs once",
      Preferences.Key.usedBeforePlus: "not asked yet: usedBeforePlus keeps its answer",
    ]
    let every = try Self.keys180()
    XCTAssertGreaterThan(every.count, 70, "the keys found in Preferences.swift")
    for key in every {
      XCTAssertTrue(
        defaults.keys.contains(key) || readWithOwn[key] != nil,
        "\(key) has no registered default: register one in Preferences.register, or add it here with what it reads as")
    }
    for key in readWithOwn.keys {
      XCTAssertTrue(every.contains(key), "\(key) is no longer a setting")
      XCTAssertFalse(defaults.keys.contains(key), "\(key) has a registered default now: take it from the list")
    }
    // What the registered ones read as, here before anything is set: a value each.
    for key in defaults.keys { XCTAssertNotNil(defaults.object(forKey: key), key) }
  }

  /// An app in use before 1.9.0 has kept its window's place, a new one hasn't yet: asked once, the answer stays.
  func testUsedBeforePlus() throws {
    for before in [true, false] {
      let name = "used before plus \(UUID().uuidString)"
      let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
      defer { defaults.removePersistentDomain(forName: name) }
      let frame = "NSWindow Frame tinySA Screen"
      if before { defaults.set("0 0 960 709 0 0 3440 1410 ", forKey: frame) }
      XCTAssertEqual(Preferences.usedBeforePlus(in: defaults), before)
      if before { defaults.removeObject(forKey: frame) } else { defaults.set("0 0 960 709 0 0 3440 1410 ", forKey: frame) }
      XCTAssertEqual(Preferences.usedBeforePlus(in: defaults), before)
    }
  }
}
