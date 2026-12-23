import AppKit
import TinySAKit

/// The app's settings, kept in its user defaults (the Settings window binds to the same keys).
enum Preferences {
  enum Key {
    static let controlEnabled = "controlEnabled"
    static let keepRecent = "keepRecent"
    static let keepRecentSeconds = "keepRecentSeconds"
    static let recordLeadIn = "recordLeadIn"
    static let recordLongest = "recordLongest"
    static let gifShowsDate = "gifShowsDate"
    static let gifShowsTime = "gifShowsTime"
    static let gifShowsElapsed = "gifShowsElapsed"
    static let gifShowsProgress = "gifShowsProgress"
    static let gifShowsSpeed = "gifShowsSpeed"
    static let gifLoops = "gifLoops"
    static let gifPauseAtEnd = "gifPauseAtEnd"
    static let gifScale = "gifScale"
    static let savedBands = "savedBands"
    static let bandList = "bandList"
    static let analyzerMarkers = "analyzerMarkers"
    static let markersHoldTrace = "markersHoldTrace"
    /// The trace the markers hold their peaks on, from 1.7.0 (2); none written before it, when it was trace 3.
    static let markersHeldOn = "markersHeldOn"
    static let peaksBeforeMarkers = "peaksBeforeMarkers"
    /// Max Decay shown or hidden with the Max Decay button, and what the rule went by then (`DecayRule.Choice`).
    static let decayChoice = "decayChoice"
    static let checkSetupAtLaunch = "checkSetupAtLaunch"
    static let lastAnalyzerName = "lastAnalyzerName"
    /// Settings › Recommended Setup › Ref level hold: seconds, 0 for off, `sameAsReplay` for Instant replay memory's.
    static let refLevelHold = "refLevelHold"
    /// The reference level the hold kept as the app last ran, until it put AUTO back on: picked up at the next launch.
    static let referenceHeld = "referenceHeld"
    /// Settings › Recommended Setup › Attenuation hold: seconds, 0 for off, `sameAsReplay` for Instant replay memory's.
    static let attenuationHold = "attenuationHold"
    /// The attenuation the hold kept as the app last ran, until it put AUTO back on: picked up at the next launch.
    static let attenuationHeld = "attenuationHeld"
    /// Each item of the recommended set-up but Trace 1 (always): "setup.trace2", "setup.waterfall"…
    static func setup(_ item: AnalyzerSetup.Item) -> String { "setup.\(item.rawValue)" }
    static let peakTimes24 = "peakTimes24"
    static let customLabelsNeedCommand = "customLabelsNeedCommand"
    static let inkSeconds = "inkSeconds"
    static let floatOnTop = "floatOnTop"
    /// Settings › Appearance › Theme (`AppTheme`) and Theme color (`ThemeColor`).
    static let theme = "theme"
    static let themeColor = "themeColor"
    static let lastRecording = "lastRecording"
    /// What Theme replaced, read only until a theme is chosen: the Liquid Glass switch and the Appearance choice.
    static let liquidGlass = "liquidGlass"
    static let appearance = "appearance"
    static let peakHold = "peakHold"
    static let peakWindow = "peakWindow"
    static let peakCount = "peakCount"
    /// Which tops get labels (`PeakRule`): whole decibels over the floor, whole percent of the way up to the strong
    /// peaks.
    static let peakMinHeight = "peakMinHeight"
    static let peakRelativeHeight = "peakRelativeHeight"
    static let peakColor = "peakColor"
    static let lineAtPeakMinimum = "lineAtPeakMinimum"
    static let allowLabelOverflow = "allowLabelOverflow"
    static let peakDisplay = "peakDisplay"
    static let sideList = "peakSideList"
    static let sideListTextSize = "sideListTextSize"
    static let peakListOrder = "peakListOrder"
    static let peakListReversed = "peakListReversed"
    static let peakLabelColor = "peakLabelColor"
    static let peakSounds = "peakSounds"
    static let peakSoundVolume = "peakSoundVolume"
    static let peakEnterVolume = "peakEnterVolume"
    /// The Leave volume since the sonar's returns were evened with its pings, 20 dB louder.
    static let peakLeaveVolume = "peakLeaveLevel"
    /// The trial builds' Leave volume, before that: moved across once by migrateSounds.
    static let peakLeaveVolumeBefore = "peakLeaveVolume"
    /// Set by the trial builds that had already moved it to the evened scale: then it moves as it is.
    static let peakSonarEvenedBefore = "peakSonarEvened"
    static let peakSoundKind = "peakSoundKind"
    static let sonarType = "sonarType"
    static let peakEnterSound = "peakEnterSound"
    static let peakLeaveSound = "peakLeaveSound"
    static let screenshotPeaks = "screenshotPeaks"
    static let gifPeaks = "gifPeaks"
    static let gifFreshPeaks = "gifFreshPeaks"
    static let gifSpeed = "gifSpeed"
    static let gifFramesPerSecond = "gifFramesPerSecond"
    static let gifHoldSeconds = "gifHoldSeconds"
    static let gifPeakCount = "gifPeakCount"
    static let gifAllowLabelOverflow = "gifAllowLabelOverflow"
    static let gifTheme = "gifTheme"
    static let saveFolderBookmark = "saveFolderBookmark"
    static let saveFolderPath = "saveFolderPath"
    static let editorWidth = "editorWidth"
    static let editorHeight = "editorHeight"
    /// Set once Instant replay memory and Stop recording after were put at 5 minutes (`useFiveMinutes`).
    static let fiveMinutesSet = "fiveMinutesSet"
    /// Set once Number of peaks was put at 15 in the window and the GIF editor (`useFifteenPeaks`).
    static let fifteenPeaksSet = "fifteenPeaksSet"
    /// Whether the app was in use before 1.9.0 gave it its name of now (`usedBeforePlus`).
    static let usedBeforePlus = "usedBeforePlus"
  }

  /// The app's settings: the command line run through its link to the app's program reads the app's too. Every
  /// SwiftUI setting names this store (`@AppStorage(…, store: Preferences.defaults)`), so the two never part.
  static let defaults: UserDefaults = {
    #if DEBUG
      if let own = TestSettings.own { return own }
    #endif
    #if !STORE_EDITION
      if Bundle.main.bundleIdentifier == nil, let id = CommandLineTool.appBundle.bundleIdentifier,
        let app = UserDefaults(suiteName: id)
      {
        return app
      }
    #endif
    return .standard
  }()

  /// How programs' GIFs and screenshots hold the peaks: the window's period and count, shown as the window shows
  /// them (Labels or a Box), in the look of the app's own GIFs (`gifLook`). `tinysa-screen screenshot` drew labels
  /// while the window showed a Box, though File › Save Screenshot and the command's help went by the window, and a
  /// program's GIF had no wash, so a label leaving went in one frame while the app's dissolved (1.8.0).
  static var programPeaks: Automation.PeakSettings {
    Automation.PeakSettings(
      window: peakWindow, count: peakCount, look: gifLook(peakDisplay == .box ? .box : .labels), rule: peakRule(),
      labelsAbove: gifAllowLabelOverflow(), theme: programTheme(),
      lightLook: inColours(of: .light) { gifLook(peakDisplay == .box ? .box : .labels) })
  }

  /// The settings' defaults: a setting never changed has its default, whatever an earlier version had. Among them, the
  /// peak hold is on and shown as labels with 15 peaks, and the editor's GIFs play at 10× and label their 15 highest
  /// peaks, held for the entire recording.
  static func register(in defaults: UserDefaults = Preferences.defaults) {
    migrateTheme(in: defaults, glassOffered: LookChoice.offered)
    migrateSounds(in: defaults)
    var setUp: [String: Any] = [Key.checkSetupAtLaunch: true]
    for item in AnalyzerSetup.Item.allCases { setUp[Key.setup(item)] = true }
    setUp[Key.refLevelHold] = refLevelHoldSameAsReplay
    setUp[Key.attenuationHold] = refLevelHoldSameAsReplay
    defaults.register(defaults: setUp)
    defaults.register(defaults: [
      Key.controlEnabled: true,
      Key.keepRecent: true,
      Key.keepRecentSeconds: 300,
      Key.recordLeadIn: 5,
      Key.recordLongest: 300,
      Key.gifShowsDate: true,
      Key.gifShowsTime: true,
      Key.gifShowsElapsed: true,
      Key.gifShowsProgress: true,
      Key.gifShowsSpeed: true,
      Key.gifLoops: true,
      Key.gifPauseAtEnd: 3,
      Key.gifScale: 2,
      Key.inkSeconds: 3,
      Key.floatOnTop: false,
      Key.themeColor: ThemeColor.macOS.rawValue,
      Key.peakHold: true,
      Key.peaksBeforeMarkers: true,
      Key.peakWindow: 60,  // the latest minute, as a monitor holds peaks; 0 keeps them until cleared
      Key.peakColor: PeakColor.cyan.rawValue,
      Key.lineAtPeakMinimum: false,
      Key.allowLabelOverflow: true,
      Key.peakCount: defaultPeakCount,
      Key.peakMinHeight: Int(PeakRule.standard.minimumHeight),
      Key.peakRelativeHeight: Int(PeakRule.standard.relativeHeight),
      Key.peakDisplay: PeakDisplay.labels.rawValue,
      Key.sideListTextSize: SideListTextSize.medium.rawValue,
      Key.peakLabelColor: PeakColor.accent.rawValue,
      Key.peakSounds: true,
      Key.peakEnterVolume: PeakSoundLevel.enter,
      Key.peakLeaveVolume: PeakSoundLevel.leave,
      Key.peakEnterSound: defaultPeakEnterSound,
      Key.peakLeaveSound: defaultPeakLeaveSound,
      Key.screenshotPeaks: true,
      Key.gifTheme: GIFTheme.window.rawValue,
      Key.gifPeaks: GIFPeaks.labels.rawValue,
      Key.gifFreshPeaks: true,
      Key.gifSpeed: 10,
      Key.gifFramesPerSecond: 0,  // every frame
      Key.gifHoldSeconds: 0,  // the entire recording
      Key.gifPeakCount: defaultPeakCount,
      Key.gifAllowLabelOverflow: true,
    ])
  }

  /// Once, the first time a version from 1.6.0 on runs: Instant replay memory and Stop recording after at 5 minutes,
  /// whatever they were (5 minutes is their default from 1.6.0, which also offers 10).
  static func useFiveMinutes(in defaults: UserDefaults = Preferences.defaults) {
    guard !defaults.bool(forKey: Key.fiveMinutesSet) else { return }
    defaults.set(true, forKey: Key.keepRecent)
    defaults.set(300, forKey: Key.keepRecentSeconds)
    defaults.set(300, forKey: Key.recordLongest)
    defaults.set(true, forKey: Key.fiveMinutesSet)
  }

  /// Number of peaks to begin with, in the window and the GIF editor, from 1.8.0: labels stay near their peaks however
  /// many there are.
  static let defaultPeakCount = 15

  /// Once, the first time a version from 1.8.0 on runs: Number of peaks at 15 in the window and the GIF editor,
  /// whatever they were. With tinySA Markers chosen then, the window's stays as it is, the markers' number, and the
  /// GIF editor's still goes to 15, as GIFs never show the tinySA's markers. A number chosen after is kept.
  static func useFifteenPeaks(in defaults: UserDefaults = Preferences.defaults) {
    guard !defaults.bool(forKey: Key.fifteenPeaksSet) else { return }
    if !defaults.bool(forKey: Key.analyzerMarkers) { defaults.set(defaultPeakCount, forKey: Key.peakCount) }
    defaults.set(defaultPeakCount, forKey: Key.gifPeakCount)
    defaults.set(true, forKey: Key.fifteenPeaksSet)
  }

  /// Whether turning on tinySA Markers with Number of peaks at `count` says that only the tinySA's 8 are marked: for a
  /// number chosen over 8, not for the default 15, which means as many as there are.
  static func saysOnlyEightMarked(_ count: Int) -> Bool {
    count > AnalyzerMarkers.count && count != defaultPeakCount
  }

  /// Peaks › List up to 1.7, a choice beside Labels and Box: Labels with the Side List on from 1.8.0, which shows the
  /// list beside the screen as before.
  static func moveListToSideList(in defaults: UserDefaults = Preferences.defaults) {
    guard defaults.string(forKey: Key.peakDisplay) == "list" else { return }
    defaults.set(PeakDisplay.labels.rawValue, forKey: Key.peakDisplay)
    defaults.set(true, forKey: Key.sideList)
  }

  /// Peaks › Side List: the list beside the screen, with Labels, Box or tinySA Markers. Off unless chosen.
  static var sideList: Bool {
    get { defaults.bool(forKey: Key.sideList) }
    set { defaults.set(newValue, forKey: Key.sideList) }
  }

  /// The side list's text size: Medium unless changed (View › Larger Text and Smaller Text, Settings).
  static var sideListTextSize: SideListTextSize {
    get { SideListTextSize(rawValue: defaults.string(forKey: Key.sideListTextSize) ?? "") ?? .medium }
    set { defaults.set(newValue.rawValue, forKey: Key.sideListTextSize) }
  }

  /// The latest GIF made, for Last recording and ⌘O after the app starts again: nil once its file is gone.
  static var lastRecording: URL? {
    get {
      guard let path = defaults.string(forKey: Key.lastRecording), FileManager.default.fileExists(atPath: path) else {
        return nil
      }
      return URL(fileURLWithPath: path)
    }
    set { defaults.set(newValue?.path, forKey: Key.lastRecording) }
  }

  /// Clicks on the picture tap the analyzer's screen.
  static var controlEnabled: Bool {
    get { defaults.bool(forKey: Key.controlEnabled) }
    set { defaults.set(newValue, forKey: Key.controlEnabled) }
  }

  /// The latest seconds kept in memory, for Record to start before it's pressed (and for the command line's capture):
  /// 0 when off, ten minutes at most.
  static var keptSeconds: Int {
    defaults.bool(forKey: Key.keepRecent)
      ? min(max(defaults.integer(forKey: Key.keepRecentSeconds), 5), Int(FrameRecorder.longestAllowed)) : 0
  }

  /// Ref level hold's choice that follows Instant replay memory (its default).
  static let refLevelHoldSameAsReplay = -1

  /// How long the reference level hold keeps a level AUTO raised after the last strong signal: Instant replay memory's
  /// length by default (5 minutes while that's off), so a replay never shows the graph drop back after a rise; nil
  /// when the hold is off.
  static var refLevelHoldSeconds: TimeInterval? {
    let choice = defaults.integer(forKey: Key.refLevelHold)
    if choice == refLevelHoldSameAsReplay { return TimeInterval(keptSeconds > 0 ? keptSeconds : 300) }
    return choice > 0 ? TimeInterval(choice) : nil
  }

  /// How long the attenuation hold keeps an attenuation after the signals need less: Instant replay memory's length by
  /// default (5 minutes while that's off), so a replay never shows the floor drop; nil when the hold is off.
  static var attenuationHoldSeconds: TimeInterval? {
    let choice = defaults.integer(forKey: Key.attenuationHold)
    if choice == refLevelHoldSameAsReplay { return TimeInterval(keptSeconds > 0 ? keptSeconds : 300) }
    return choice > 0 ? TimeInterval(choice) : nil
  }

  /// The attenuation the hold keeps, saved as it changes, for the next launch after a crash.
  static var attenuationHeld: Double? {
    get { defaults.object(forKey: Key.attenuationHeld) as? Double }
    set {
      if let newValue { defaults.set(newValue, forKey: Key.attenuationHeld) } else {
        defaults.removeObject(forKey: Key.attenuationHeld)
      }
    }
  }

  /// The level the reference level hold keeps, saved as it changes: one left held when the app last quit without
  /// letting go of the analyzer (a crash) is picked up at the next launch.
  static var referenceHeld: Double? {
    get { defaults.object(forKey: Key.referenceHeld) as? Double }
    set {
      if let newValue { defaults.set(newValue, forKey: Key.referenceHeld) } else {
        defaults.removeObject(forKey: Key.referenceHeld)
      }
    }
  }

  /// The seconds a recording starts before Record is pressed, as far back as the seconds kept go.
  static var recordLeadIn: Int { min(max(defaults.integer(forKey: Key.recordLeadIn), 0), keptSeconds) }

  /// The longest a recording runs after Record is pressed, from one minute to ten.
  static var recordLongest: Int {
    min(max(defaults.integer(forKey: Key.recordLongest), 60), Int(FrameRecorder.longestAllowed))
  }

  /// The peak hold's look in a GIF shown `peaks` way, the GIF light or dark; nil for none.
  static func gifPeakLook(_ peaks: GIFPeaks, in appearance: PictureTheme = .dark) -> PeakLook? {
    guard peaks != .none else { return nil }
    return inColours(of: appearance) { gifLook(peaks == .box ? .box : .labels) }
  }

  /// A look's colours as `appearance` has them: a light picture's as a light window has the Mac's and the theme's
  /// colours, some of which are a little different in light and in dark. A dark one's as they are now.
  private static func inColours(of appearance: PictureTheme, _ look: () -> PeakLook) -> PeakLook {
    guard appearance == .light, let aqua = NSAppearance(named: .aqua) else { return look() }
    var made: PeakLook?
    aqua.performAsCurrentDrawingAppearance { made = look() }
    return made ?? look()
  }

  /// The peaks' look in a GIF or a screenshot, the app's and programs' alike: the window's colours and clock, new
  /// labels washed and those leaving dissolved (`PeakOverlay.gifWash`, which a screenshot doesn't draw).
  static func gifLook(_ readouts: PeakLook.Readouts) -> PeakLook {
    PeakLook(
      color: peakColor.gifColor, readouts: readouts, labelColor: peakLabelColor.gifColor, hours24: peakTimes24,
      wash: PeakOverlay.gifWash)
  }

  /// The peak hold's look in a screenshot, light or dark: its colour, its readouts in a box or beside each peak.
  static func peakLook(in appearance: PictureTheme) -> PeakLook {
    inColours(of: appearance) {
      PeakLook(
        color: peakColor.gifColor, readouts: peakDisplay.picture, labelColor: peakLabelColor.gifColor,
        hours24: peakTimes24)
    }
  }

  /// Settings › GIFs › Theme: as the window is unless another is chosen. A program's GIFs and
  /// pictures go by it only when it asks for the window's, and are dark unless it asks, since programs read them by their colours.
  static func gifTheme(in defaults: UserDefaults = Preferences.defaults) -> GIFTheme {
    GIFTheme(rawValue: defaults.string(forKey: Key.gifTheme) ?? "") ?? .window
  }

  /// Light or dark, for a program's GIF or picture made now where it asks for the window's (`ThemeChoice.window`), as the
  /// app's own are. Asked off the main thread, and by the command line with no app open, so it goes by the settings and
  /// the Mac's appearance as the app last had it (`MacAppearance`), not by a window.
  static func programTheme(
    in defaults: UserDefaults = Preferences.defaults, glass: Bool = LookChoice.runsGlassCopy, macIsLight: Bool = MacAppearance.isLight
  ) -> PictureTheme {
    let chosen = theme(in: defaults, glassOffered: LookChoice.offered).appearance
    let light: Bool
    switch AppAppearance.worn(chosen: chosen, glass: glass) {
    case .light: light = true
    case .dark: light = false
    case .system: light = macIsLight
    }
    return gifTheme(in: defaults).now(windowIsLight: light)
  }

  /// Light or dark, for a GIF or a screenshot made now.
  static func pictureTheme(in defaults: UserDefaults = Preferences.defaults) -> PictureTheme {
    gifTheme(in: defaults).now(windowIsLight: GIFTheme.windowIsLight())
  }

  /// The peaks' times on a 24-hour clock ("17:05:32"), in the window, its list, screenshots and GIFs.
  static var peakTimes24: Bool { defaults.bool(forKey: Key.peakTimes24) }

  /// Custom labels are added and taken away with ⌘-click only, as up to 1.7: every plain click is the tinySA's. Off
  /// unless chosen.
  static var customLabelsNeedCommand: Bool {
    get { defaults.bool(forKey: Key.customLabelsNeedCommand) }
    set { defaults.set(newValue, forKey: Key.customLabelsNeedCommand) }
  }

  /// The peak labels' colour: their edges, and the arrows from labels moved away from their peaks. The Mac's accent
  /// colour unless one was chosen (orange up to 1.7, which a choice of it keeps).
  static var peakLabelColor: PeakColor {
    PeakColor(rawValue: defaults.string(forKey: Key.peakLabelColor) ?? "") ?? .accent
  }

  /// Whether labels coming and going play their sounds (Settings › Peak Sounds › Peak sounds, Peaks › Peak Sounds).
  static var peakSounds: Bool {
    get { defaults.bool(forKey: Key.peakSounds) }
    set { defaults.set(newValue, forKey: Key.peakSounds) }
  }
  /// How loud they play, apart from the Mac's volume.
  static var enterVolume: Int { step(Key.peakEnterVolume, PeakSoundLevel.enter) }
  static var leaveVolume: Int { step(Key.peakLeaveVolume, PeakSoundLevel.leave) }
  private static func step(_ key: String, _ standard: Int) -> Int {
    let step = defaults.object(forKey: key) == nil ? standard : defaults.integer(forKey: key)
    return min(max(step, PeakSoundLevel.steps.lowerBound), PeakSoundLevel.steps.upperBound)
  }

  /// The sound each part plays (Settings › Peak Sounds › Peak enter sound and Peak leave sound): a sound's name
  /// (`PeakSounds.list`), a sonar sound or another, empty for none.
  static var peakEnterSound: String { defaults.string(forKey: Key.peakEnterSound) ?? defaultPeakEnterSound }
  static var peakLeaveSound: String { defaults.string(forKey: Key.peakLeaveSound) ?? defaultPeakLeaveSound }
  /// Each one's default: the sonar's ping, and its return.
  static let defaultPeakEnterSound = SonarType.standard.ping
  static let defaultPeakLeaveSound = SonarType.standard.returnSound

  static var enterSound: String { peakEnterSound }
  static var leaveSound: String { peakLeaveSound }

  /// Settings › Peaks had Sounds (Sonar or Other) and Sonar's type (Standard, Deep Water or Short Pulse) up to 1.8.0's
  /// two pop-ups: a sonar type chosen becomes its ping and return in them, and Other keeps the two it had. Its one
  /// Volume becomes the two sliders' steps (`PeakSoundVolume.steps`). Once, as each is found, and they go. Sonar Deep
  /// Water Return chosen becomes Sonar Abyss, its new name. A Leave volume of the trial builds'
  /// (`peakLeaveVolumeBefore`) moves to its key of now, 4 steps down, never under 1, when it was for a sonar return, as
  /// the returns were evened with the pings, 20 dB louder: so it sounds as it did. A trial build that had moved it
  /// already (`peakSonarEvenedBefore`) leaves it as it is. Nothing is written for settings that
  /// hold none of these. Only what's stored decides: the trial key has no registered default, and the leave sound's is
  /// the one read when none is stored, so defaults registered before this runs change nothing.
  static func migrateSounds(in defaults: UserDefaults) {
    if let volume = defaults.string(forKey: Key.peakSoundVolume) {
      let steps = (PeakSoundVolume(rawValue: volume) ?? .medium).steps
      defaults.set(steps.enter, forKey: Key.peakEnterVolume)
      defaults.set(steps.leave, forKey: Key.peakLeaveVolume)
      defaults.removeObject(forKey: Key.peakSoundVolume)
      defaults.removeObject(forKey: Key.peakLeaveVolumeBefore)
    }
    if defaults.object(forKey: Key.peakLeaveVolumeBefore) != nil {
      var step = defaults.integer(forKey: Key.peakLeaveVolumeBefore)
      let sound = defaults.string(forKey: Key.peakLeaveSound) ?? defaultPeakLeaveSound
      if sonarReturns.contains(sound), !defaults.bool(forKey: Key.peakSonarEvenedBefore) {
        step = max(step - 4, PeakSoundLevel.steps.lowerBound)
      }
      defaults.set(step, forKey: Key.peakLeaveVolume)
      defaults.removeObject(forKey: Key.peakLeaveVolumeBefore)
    }
    if defaults.object(forKey: Key.peakSonarEvenedBefore) != nil {
      defaults.removeObject(forKey: Key.peakSonarEvenedBefore)
    }
    // Sonar Deep Water Return is Sonar Abyss now, the same sound.
    if defaults.string(forKey: Key.peakLeaveSound) == "Sonar Deep Water Return" {
      defaults.set("Sonar Abyss", forKey: Key.peakLeaveSound)
    }
    let kind = defaults.string(forKey: Key.peakSoundKind)
    let type = defaults.string(forKey: Key.sonarType)
    guard kind != nil || type != nil else { return }
    if kind != PeakSoundKind.other.rawValue {
      let sonar = SonarType(rawValue: type ?? "") ?? .standard
      defaults.set(sonar.ping, forKey: Key.peakEnterSound)
      defaults.set(sonar.returnSound, forKey: Key.peakLeaveSound)
    }
    defaults.removeObject(forKey: Key.peakSoundKind)
    defaults.removeObject(forKey: Key.sonarType)
  }
  /// The sonar's returns as they were before their evening, by their names then.
  private static let sonarReturns: Set = [
    "Sonar Return", "Sonar Shallows", "Sonar Undertow", "Sonar Abyss", "Sonar Echo", "Sonar Deep Water Return",
  ]

  /// How the window shows the peak hold's readouts: beside each peak, in a box, or in a list beside the screen.
  static var peakDisplay: PeakDisplay {
    PeakDisplay(rawValue: defaults.string(forKey: Key.peakDisplay) ?? "") ?? .labels
  }

  /// How the list beside the screen orders its peaks: by time unless the person chose by frequency or by level.
  static var peakListOrder: PeakLog.Order {
    get { PeakLog.Order(rawValue: defaults.string(forKey: Key.peakListOrder) ?? "") ?? .time }
    set { defaults.set(newValue.rawValue, forKey: Key.peakListOrder) }
  }

  /// The side list's order turned the other way round from its column's first click (its head clicked again). Up to
  /// 1.8 there was no other way: an order kept from then is its column's first click.
  static var peakListReversed: Bool {
    get { defaults.bool(forKey: Key.peakListReversed) }
    set { defaults.set(newValue, forKey: Key.peakListReversed) }
  }

  /// Screenshots show the peak hold while it's on.
  static var screenshotPeaks: Bool { defaults.bool(forKey: Key.screenshotPeaks) }

  /// Seconds a pen stroke stays before it fades.
  static var inkSeconds: Int { min(max(defaults.integer(forKey: Key.inkSeconds), 1), 30) }

  /// The peak hold drawn over the picture.
  static var peakHold: Bool {
    get { defaults.bool(forKey: Key.peakHold) }
    set { defaults.set(newValue, forKey: Key.peakHold) }
  }

  /// The Peaks menu's last choice: the analyzer's own markers on the highest peaks, and the app's peak hold off (the
  /// two never show together).
  static var analyzerMarkers: Bool {
    get { defaults.bool(forKey: Key.analyzerMarkers) }
    set { defaults.set(newValue, forKey: Key.analyzerMarkers) }
  }

  /// What the Peaks menu had before tinySA Markers, to go back to once the tinySA's markers are gone: the window's peaks
  /// (shown the kept way, `peakDisplay`), or None. Kept across launches, as the choice is; the window's peaks when not
  /// known (chosen before 1.7.0).
  static var peaksBeforeMarkers: Bool {
    get { defaults.bool(forKey: Key.peaksBeforeMarkers) }
    set { defaults.set(newValue, forKey: Key.peaksBeforeMarkers) }
  }

  /// The analyzer's markers hold their peaks on a trace the app took for them, to be put back as it was with them: kept
  /// across launches, as the analyzer keeps it.
  static var markersHoldTrace: Bool { markersHeldOn != nil }

  /// The trace the analyzer's markers hold their peaks on (`AnalyzerMarkers.holdTrace`, Trace 2), or nil while they
  /// don't hold them on one the app took. Before 1.7.0 it was Trace 3 (`AnalyzerMarkers.formerHoldTrace`), and none was
  /// written: a hold from then reads as Trace 3, until the app moves it (`AppDelegate.moveMarkersHold`).
  static func markersHeldOn(in defaults: UserDefaults = Preferences.defaults) -> Int? {
    guard defaults.bool(forKey: Key.markersHoldTrace) else { return nil }
    let held = defaults.integer(forKey: Key.markersHeldOn)
    return held == AnalyzerMarkers.holdTrace ? held : AnalyzerMarkers.formerHoldTrace
  }

  static var markersHeldOn: Int? {
    get { markersHeldOn() }
    set { setMarkersHeldOn(newValue) }
  }

  /// The same written to `defaults`: put back to what it was when the markers' commands fail, Trace 3 too.
  static func setMarkersHeldOn(_ held: Int?, in defaults: UserDefaults = Preferences.defaults) {
    defaults.set(held != nil, forKey: Key.markersHoldTrace)
    if let held { defaults.set(held, forKey: Key.markersHeldOn) }
  }

  /// What Reset sets (Settings › Recommended Setup), and what programs' work and the check at launch set up: Trace 1
  /// always, the rest as checked.
  static var setupItems: Set<AnalyzerSetup.Item> {
    Set(AnalyzerSetup.Item.allCases.filter { AnalyzerSetup.Item.required.contains($0) || defaults.bool(forKey: Key.setup($0)) })
  }

  /// Whether the app looks at the analyzer's set-up as it's found, the first time each launch, and offers to put what
  /// differs as recommended.
  static var checkSetupAtLaunch: Bool {
    get { defaults.bool(forKey: Key.checkSetupAtLaunch) }
    set { defaults.set(newValue, forKey: Key.checkSetupAtLaunch) }
  }

  /// What the analyzer last called itself over USB ("tinySA ULTRA+ ZS407 · v1.4-333"), for its range while a program
  /// feeds its pictures.
  static var lastAnalyzerName: String? {
    get { defaults.string(forKey: Key.lastAnalyzerName) }
    set { defaults.set(newValue, forKey: Key.lastAnalyzerName) }
  }

  /// Programs' work as the settings have it: their peaks' look, and the analyzer's recommended set-up.
  static func configure(_ automation: Automation) {
    automation.peakSettings = { Preferences.programPeaks }
    automation.setupItems = { Preferences.setupItems }
    automation.setup.hidesDecay = { Preferences.decayHidden }
    automation.setup.keptTrace = { Preferences.keptTrace }
    automation.ownMarkersChosen = { Preferences.analyzerMarkers }
    automation.keptTrace = { Preferences.keptTrace }
  }

  /// The trace the tinySA's own markers hold their peaks on while they're chosen, left as it is by set-ups (Max Decay
  /// moving to Trace 3 while it's Trace 2), or nil.
  static var keptTrace: Int? { analyzerMarkers ? markersHeldOn : nil }

  /// Whether the rule hides the tinySA's Max Decay now (`AnalyzerTraces.hidesDecay`): peaks kept, by Peak hold or the
  /// tinySA's own markers, for under a minute (Peak hold time). The person's choice with the Max Decay button wins over
  /// it while it stands (`decayHidden`).
  static var hidesDecay: Bool { hidesDecay() }

  /// The same from `defaults`, the peaks counted as kept also when `alsoKept` (the window's, off while Trace 1 isn't
  /// live).
  static func hidesDecay(in defaults: UserDefaults = Preferences.defaults, alsoKept: Bool = false) -> Bool {
    let kept = alsoKept || defaults.bool(forKey: Key.peakHold) || defaults.bool(forKey: Key.analyzerMarkers)
    return AnalyzerTraces.hidesDecay(peaksKept: kept, holdSeconds: max(defaults.integer(forKey: Key.peakWindow), 0))
  }

  /// Whether Max Decay is hidden as wanted now: as the person chose with the Max Decay button while that choice stands
  /// (`DecayRule.Choice`), else as the rule has it (`hidesDecay`). Programs' set-ups, the command line's, Reset and the
  /// check at launch go by it; the window counts its peaks off for Trace 1 (`peaksOff`) as shown that way.
  static var decayHidden: Bool { decayHidden() }

  static func decayHidden(in defaults: UserDefaults = Preferences.defaults, peaksOff: PeakDisplay? = nil) -> Bool {
    DecayRule.hidden(
      rule: hidesDecay(in: defaults, alsoKept: peaksOff != nil), choice: decayChoice(in: defaults),
      basis: decayBasis(in: defaults, peaksOff: peaksOff))
  }

  /// What the rule for Max Decay goes by now (`DecayRule.Basis`): the Peaks menu's choice, the window's peaks off only
  /// while Trace 1 isn't live (`peaksOff`) counted as shown that way, and Peak hold time.
  static func decayBasis(in defaults: UserDefaults = Preferences.defaults, peaksOff: PeakDisplay? = nil)
    -> DecayRule.Basis
  {
    let peaks: String
    if defaults.bool(forKey: Key.analyzerMarkers) {
      peaks = "markers"
    } else if defaults.bool(forKey: Key.peakHold) {
      peaks = (PeakDisplay(rawValue: defaults.string(forKey: Key.peakDisplay) ?? "") ?? .labels).rawValue
    } else {
      peaks = peaksOff?.rawValue ?? DecayRule.Basis.none
    }
    return DecayRule.Basis(peaks: peaks, holdSeconds: max(defaults.integer(forKey: Key.peakWindow), 0))
  }

  /// Max Decay shown or hidden with the Max Decay button, and what the rule went by then: kept across launches until
  /// it no longer stands (the window drops it then), so a Reset or the check at launch never undoes it.
  static func decayChoice(in defaults: UserDefaults = Preferences.defaults) -> DecayRule.Choice? {
    guard let kept = defaults.dictionary(forKey: Key.decayChoice), let hidden = kept["hidden"] as? Bool,
      let peaks = kept["peaks"] as? String, let under = kept["underAMinute"] as? Bool
    else { return nil }
    return DecayRule.Choice(hidden: hidden, basis: DecayRule.Basis(peaks: peaks, underAMinute: under))
  }

  static func setDecayChoice(_ choice: DecayRule.Choice?, in defaults: UserDefaults = Preferences.defaults) {
    guard let choice else { return defaults.removeObject(forKey: Key.decayChoice) }
    defaults.set(
      ["hidden": choice.hidden, "peaks": choice.basis.peaks, "underAMinute": choice.basis.underAMinute],
      forKey: Key.decayChoice)
  }

  /// Seconds the peak hold keeps a level, or nil for until it is cleared.
  static var peakWindow: TimeInterval? {
    let seconds = defaults.integer(forKey: Key.peakWindow)
    return seconds > 0 ? TimeInterval(seconds) : nil
  }

  /// The same in whole seconds, 0 for until cleared.
  static var peakWindowSeconds: Int { max(defaults.integer(forKey: Key.peakWindow), 0) }

  static var peakCount: Int { min(max(defaults.integer(forKey: Key.peakCount), 0), PeakHold.mostPeaks) }

  /// Which tops get labels, as Settings › Peaks has it (Minimum height, Relative height): the window, its GIFs
  /// and programs' peaks. The defaults where nothing is set or a value isn't a number (a setting edited by hand: `min`
  /// and `max` would let NaN through), each within its range.
  static func peakRule(in defaults: UserDefaults = Preferences.defaults) -> PeakRule {
    func value(_ key: String, _ range: ClosedRange<Double>, _ standard: Double) -> Double {
      let value = defaults.double(forKey: key)
      guard defaults.object(forKey: key) != nil, value.isFinite else { return standard }
      return min(max(value, range.lowerBound), range.upperBound)
    }
    return PeakRule(
      minimumHeight: value(Key.peakMinHeight, PeakRule.minimumHeights, PeakRule.standard.minimumHeight),
      relativeHeight: value(Key.peakRelativeHeight, PeakRule.relativeHeights, PeakRule.standard.relativeHeight))
  }

  /// How long the peak hold can keep a level, in seconds (0: until cleared), for the menu and Settings: 10 seconds to
  /// 24 hours.
  static let peakWindows = [
    0, 10, 30, 60, 120, 180, 300, 600, 900, 1800, 3600, 2 * 3600, 4 * 3600, 8 * 3600, 12 * 3600, 24 * 3600,
  ]

  /// The peak hold's colour.
  static var peakColor: PeakColor { PeakColor(rawValue: defaults.string(forKey: Key.peakColor) ?? "") ?? .cyan }

  /// Settings › Peaks › Line at peak minimum (`PeakHold.flatLine`): off unless chosen.
  static var lineAtPeakMinimum: Bool {
    get { defaults.bool(forKey: Key.lineAtPeakMinimum) }
    set { defaults.set(newValue, forKey: Key.lineAtPeakMinimum) }
  }

  /// Settings › Peaks › Allow label overflow (`PeakOverlay.roomAbove`, `LabelRoom`): on unless chosen off, read as
  /// such before the settings' first values are registered too (main.swift reads it first).
  static var allowLabelOverflow: Bool {
    get { defaults.object(forKey: Key.allowLabelOverflow) as? Bool ?? true }
    set { defaults.set(newValue, forKey: Key.allowLabelOverflow) }
  }

  /// Settings › GIFs › Allow label overflow (`GIFOptions.labelsAbove`): on unless chosen off.
  static func gifAllowLabelOverflow(in defaults: UserDefaults = Preferences.defaults) -> Bool {
    defaults.object(forKey: Key.gifAllowLabelOverflow) as? Bool ?? true
  }

  /// The window stays above other apps' windows.
  /// Settings › Appearance › Theme (`AppTheme`): Liquid Glass where it can be had, else as the Mac is, until one is
  /// chosen. Before the first choice it's what the two settings it replaced said. Read as the app starts, before
  /// the settings' first values are registered.
  static var theme: AppTheme {
    get { theme(in: defaults, glassOffered: LookChoice.offered) }
    set { defaults.set(newValue.rawValue, forKey: Key.theme) }
  }

  static func theme(in defaults: UserDefaults, glassOffered: Bool) -> AppTheme {
    AppTheme.resolved(
      stored: defaults.string(forKey: Key.theme).flatMap(AppTheme.init),
      legacyGlass: defaults.object(forKey: Key.liquidGlass) as? Bool,
      legacyAppearance: defaults.string(forKey: Key.appearance).flatMap(AppAppearance.init),
      glassOffered: glassOffered)
  }

  /// Whether the app was in use on this Mac before it was called tinySA Screen+ (1.9.0): what 1.8.2 and before kept of
  /// the window's place is there the first time it's asked, and the answer is kept.
  static func usedBeforePlus(in defaults: UserDefaults = Preferences.defaults) -> Bool {
    if let known = defaults.object(forKey: Key.usedBeforePlus) as? Bool { return known }
    let used = defaults.object(forKey: "NSWindow Frame tinySA Screen") != nil
    defaults.set(used, forKey: Key.usedBeforePlus)
    return used
  }

  /// The two settings Theme replaced, brought into it once: where either was ever set, the theme they meant is
  /// kept as the theme chosen. Where neither was, nothing is written and the theme is the one a new user gets.
  static func migrateTheme(in defaults: UserDefaults, glassOffered: Bool) {
    guard defaults.string(forKey: Key.theme) == nil,
      defaults.object(forKey: Key.liquidGlass) != nil || defaults.object(forKey: Key.appearance) != nil
    else { return }
    defaults.set(theme(in: defaults, glassOffered: glassOffered).rawValue, forKey: Key.theme)
  }

  /// Light, dark or as the Mac is, by the theme.
  static var appearance: AppAppearance { theme.appearance }

  /// Whether the theme is Liquid Glass, macOS 26's look (`LookChoice`).
  static var liquidGlass: Bool { theme.isGlass }

  /// Settings › Appearance › Theme color (`ThemeColor`): the Mac's own unless one is chosen.
  static var themeColor: ThemeColor {
    get { defaults.string(forKey: Key.themeColor).flatMap(ThemeColor.init) ?? .macOS }
    set { defaults.set(newValue.rawValue, forKey: Key.themeColor) }
  }

  static var floatOnTop: Bool {
    get { defaults.bool(forKey: Key.floatOnTop) }
    set { defaults.set(newValue, forKey: Key.floatOnTop) }
  }

  /// Where GIFs and screenshots are saved: the usual folder, or the one the editor last saved a GIF to (its Save to).
  static var saveFolder: SaveFolder {
    get {
      let bookmark = defaults.data(forKey: Key.saveFolderBookmark)
      let path = defaults.string(forKey: Key.saveFolderPath)
      return SaveFolder(
        bookmark: bookmark?.isEmpty == false ? bookmark : nil, path: path?.isEmpty == false ? path : nil)
    }
    set {
      defaults.set(newValue.bookmark ?? Data(), forKey: Key.saveFolderBookmark)
      defaults.set(newValue.path ?? "", forKey: Key.saveFolderPath)
    }
  }

  /// The name of the folder files go to now, as Finder shows it (the usual one while a chosen one can't be found).
  static var saveFolderName: String { saveFolder.place().name }

  /// The size the editor's window was last left at: the next one's.
  static var editorSize: NSSize? {
    get {
      let width = defaults.double(forKey: Key.editorWidth)
      let height = defaults.double(forKey: Key.editorHeight)
      return width > 0 && height > 0 ? NSSize(width: width, height: height) : nil
    }
    set {
      defaults.set(newValue?.width ?? 0, forKey: Key.editorWidth)
      defaults.set(newValue?.height ?? 0, forKey: Key.editorHeight)
    }
  }

  /// The bands older versions saved (Band › Save Current Span as a Band), at the top of the band list they start.
  static var savedBands: [BandPreset] {
    guard let data = defaults.data(forKey: Key.savedBands) else { return [] }
    return (try? JSONDecoder().decode([BandPreset].self, from: data)) ?? []
  }

  /// The Band menu's bands, as the user arranges them (Band › Edit Band List): until they first change it, the
  /// built-in bands, after any they saved before.
  static var bandList: BandList {
    get {
      guard let data = defaults.data(forKey: Key.bandList), let list = try? JSONDecoder().decode(BandList.self, from: data)
      else { return .starting(saved: savedBands) }
      return list
    }
    set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.bandList) }
  }
}

/// How the peak hold's readouts show: beside each peak (when, the megahertz and the level), or in a box over the graph
/// (each peak numbered). The list beside the screen is Peaks › Side List, with either (`Preferences.sideList`).
enum PeakDisplay: String, CaseIterable, Identifiable {
  case labels, box

  var id: String { rawValue }
  var name: String {
    switch self {
    case .labels: return "Labels"
    case .box: return "Box"
    }
  }

  /// As the Peaks button's menu says it.
  var menuTitle: String { name }

  /// Its key in the Peaks menu.
  var shortcut: Shortcut { self == .labels ? .labelsPeaks : .boxPeaks }

  /// In the window.
  var window: PeakLook.Readouts { self == .labels ? .labels : .box }
  /// In a GIF or a screenshot.
  var picture: PeakLook.Readouts { window }
}

/// The side list's text size: Small as up to 1.7, Medium and Large two steps larger. Every part of the list scales
/// with it, and the list widens to fit.
enum SideListTextSize: String, CaseIterable, Identifiable, Comparable {
  case small, medium, large

  var id: String { rawValue }
  var name: String { rawValue.capitalized }
  /// How much larger than Small.
  var scale: CGFloat {
    switch self {
    case .small: return 1
    case .medium: return 1.15
    case .large: return 1.3
    }
  }

  /// One step larger or smaller, nil past Large or Small.
  var larger: SideListTextSize? { self == .small ? .medium : self == .medium ? .large : nil }
  var smaller: SideListTextSize? { self == .large ? .medium : self == .medium ? .small : nil }

  static func < (a: SideListTextSize, b: SideListTextSize) -> Bool { a.scale < b.scale }
}

/// How a GIF shows the peak hold where it was on while recording: not at all, its peaks labeled beside them, or in a
/// box over the graph (a GIF has no room for the window's list).
enum GIFPeaks: String, CaseIterable, Identifiable {
  case none, labels, box

  var id: String { rawValue }
  var name: String { rawValue.capitalized }
}

/// Settings › GIFs › Theme: whether the app's GIFs and screenshots are light or dark.
enum GIFTheme: String, CaseIterable, Identifiable {
  /// Light while the window is light (the Light theme, or Auto on a light Mac), dark otherwise.
  case window
  case light, dark

  var id: String { rawValue }
  var name: String { self == .window ? "Match Window" : rawValue.capitalized }

  static let title = "Theme"

  func now(windowIsLight: Bool) -> PictureTheme {
    switch self {
    case .window: return windowIsLight ? .light : .dark
    case .light: return .light
    case .dark: return .dark
    }
  }

  /// Whether the window is light now, asked on the main thread. Liquid Glass's is always dark. Tests say.
  static var windowIsLight: () -> Bool = {
    MainActor.assumeIsolated { !ToolbarLook.glass && !Look.isDark(NSApplication.shared.effectiveAppearance) }
  }
}

/// The peak hold's colours. The analyzer draws its own traces yellow, green, red and magenta (traces 1 to 4 on a
/// tinySA Ultra, 3 and 4 the other way round on the original), so the default is cyan, which none of them is: the held
/// line never passes for one of the analyzer's (a green max hold, say). Yellow isn't offered: the held line runs along
/// the yellow live trace.
enum PeakColor: String, CaseIterable, Identifiable {
  /// The Mac's own theme colour (System Settings › Appearance: Color under Theme since macOS 26, Accent color up to
  /// macOS 15; `NSColor.controlAccentColor` either way), followed as it changes: a choice for the labels, and their
  /// default. The rest are fixed colours. Its stored name is from before the Mac renamed it.
  case accent
  case cyan, green, magenta, orange, red, white

  /// The fixed colours: the peak line's choices.
  static let fixed = allCases.filter { $0 != .accent }

  var id: String { rawValue }
  var name: String { self == .accent ? "Theme Color" : rawValue.capitalized }

  /// Where the Mac's theme colour is chosen, as this macOS names it. Apple's Mac User Guide has the setting as
  /// "Accent color" for macOS 13, 14 and 15 and as "Color", under Theme, from macOS 26 (there is no version between).
  static var themeColorPlace: String {
    if #available(macOS 26.0, *) { return "System Settings › Appearance, under Theme" }
    return "System Settings › Appearance, as Accent color"
  }

  var color: NSColor {
    switch self {
    case .accent: return ThemeColor.color
    case .cyan: return NSColor(srgbRed: 0.15, green: 0.9, blue: 1, alpha: 1)
    case .green: return NSColor(srgbRed: 0.25, green: 1, blue: 0.25, alpha: 1)
    case .magenta: return NSColor(srgbRed: 1, green: 0.25, blue: 1, alpha: 1)
    case .orange: return NSColor(srgbRed: 1, green: 0.6, blue: 0.1, alpha: 1)
    case .red: return NSColor(srgbRed: 1, green: 0.3, blue: 0.3, alpha: 1)
    case .white: return NSColor(white: 0.95, alpha: 1)
    }
  }

  /// The colour in a GIF or a screenshot: as it is now, so a recording keeps the accent colour of when it was made.
  var gifColor: PeakLook.Color { Self.look(color) }

  /// A colour as a GIF has it, in sRGB bytes: the Mac's accent colour as it is now. Orange where a colour has no
  /// such form.
  static func look(_ color: NSColor) -> PeakLook.Color {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let parts = color.cgColor.converted(to: space, intent: .defaultIntent, options: nil)?.components,
      parts.count >= 3
    else { return .orange }
    func byte(_ value: CGFloat) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
    return PeakLook.Color(red: byte(parts[0]), green: byte(parts[1]), blue: byte(parts[2]))
  }

  /// The ink for words on `color` (a label added by hand is filled in the labels' colour): black, or white where
  /// that reads better, as on a purple accent.
  static func words(on color: NSColor) -> NSColor { look(color).takesDarkWords ? .black : .white }

  /// A dot of the colour, for menus.
  var swatch: NSImage { Swatch.dot(color) }
}

#if DEBUG
  /// Under tests the settings are a file of the run's own, in a temporary folder that goes as the run ends. Every test
  /// run on a Mac has the same standard settings (the test runner's), so two runs at once changed each other's, and
  /// a run stopped midway left its settings for the next: a theme colour left there failed the tests that have none.
  enum TestSettings {
    /// The folder, for removing at the end.
    nonisolated(unsafe) private static var folder: String?

    static let own: UserDefaults? = {
      // The toolbar's width sweep too (TINYSA_SCREEN_SHOWCASE_TOOLBAR): what it checks hangs on the window's settings,
      // and a debug build's own domain keeps what other showcase runs left (the side list shown made its narrowest 855).
      let sweep = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_TOOLBAR"] != nil
      guard NSClassFromString("XCTestCase") != nil || sweep else { return nil }
      let path = NSTemporaryDirectory() + "tinysa-screen-tests-\(getpid())"
      guard (try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)) != nil else {
        return nil
      }
      folder = path
      atexit { if let folder = TestSettings.folder { try? FileManager.default.removeItem(atPath: folder) } }
      // A settings store named by a path is that file, and nothing in the user's Preferences.
      return UserDefaults(suiteName: path + "/settings")
    }()
  }
#endif

/// The main window's place: its frame and the screen it was on, by that screen's display number and whole frame.
/// AppKit's saved frame records the screen's visible frame, which changes with the menu bar and the Dock (1,440
/// points high at one moment and 1,410 at another on one display): no screen matched it, and the window opened on
/// the main screen. Restored onto the same screen, moved with it where the screens were arranged again, and kept
/// inside its visible frame. AppKit's own restore is what stays where the screen isn't there.
@MainActor
enum WindowPlace {
  /// Not one of the settings the app follows (`SettingsSeen`): it's saved at the end of every move.
  nonisolated static let key = "windowPlace"

  /// `frame` is the one to keep, where it isn't the window's own now (a window widened for a recording keeps the frame
  /// it narrows back to).
  static func save(_ window: NSWindow, frame: NSRect? = nil, defaults: UserDefaults = Preferences.defaults) {
    // Not in full screen, whose frame is the screen's: AppKit's own saved frame leaves it out too, and the window
    // would open next time as large as the screen without being in full screen.
    guard let screen = window.screen, !window.styleMask.contains(.fullScreen) else { return }
    defaults.set(
      [
        "frame": NSStringFromRect(frame ?? window.frame), "screen": NSStringFromRect(screen.frame),
        "display": number(of: screen) ?? 0,
      ], forKey: key)
  }

  /// The window put back on its screen; false where that screen isn't there (nothing saved, another display).
  @discardableResult
  static func restore(_ window: NSWindow, screens: [NSScreen] = NSScreen.screens, defaults: UserDefaults = Preferences.defaults)
    -> Bool
  {
    guard let saved = defaults.dictionary(forKey: key), let frame = (saved["frame"] as? String).map(NSRectFromString),
      let screenFrame = (saved["screen"] as? String).map(NSRectFromString), frame.width > 0, frame.height > 0
    else { return false }
    let display = saved["display"] as? Int ?? 0
    guard
      let screen = screens.first(where: { number(of: $0) == display && $0.frame == screenFrame })
        ?? screens.first(where: { $0.frame == screenFrame })
        ?? screens.first(where: { display != 0 && number(of: $0) == display })
    else { return false }
    window.setFrame(place(frame, savedOn: screenFrame, on: screen.frame, visible: screen.visibleFrame), display: false)
    return true
  }

  /// `frame`, saved on a screen at `savedOn`, on that screen now at `screen`, inside its `visible` part.
  nonisolated static func place(_ frame: NSRect, savedOn: NSRect, on screen: NSRect, visible: NSRect) -> NSRect {
    var place = frame.offsetBy(dx: screen.minX - savedOn.minX, dy: screen.minY - savedOn.minY)
    place.size.width = min(place.width, visible.width)
    place.size.height = min(place.height, visible.height)
    place.origin.x = min(max(place.minX, visible.minX), visible.maxX - place.width)
    place.origin.y = min(max(place.minY, visible.minY), visible.maxY - place.height)
    return place
  }

  static func number(of screen: NSScreen) -> Int? {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue
  }
}
