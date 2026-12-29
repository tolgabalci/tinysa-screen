import AppKit
import Combine
import ImageIO
import OSLog
import SwiftUI
import TinySAKit
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, NSToolbarDelegate,
  SessionDelegate
{
  static let repository = URL(string: "https://github.com/tolgabalci/tinysa-screen")!

  private let window = MainWindow(
    contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),  // sized as it opens
    styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered,
    defer: false)
  private let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
  private let session = Session()
  private var image: CGImage?
  /// Escape's way back to the analyzer's graph, while it runs.
  private var escapeRun: EscapeRun?
  /// A value typed on the Mac's keyboard for the tinySA's number keypad.
  private let typing = KeypadTyping()
  private var typingTimer: Timer?
  /// The press on the picture was the keypad's (`keypadClick`): its release is too.
  private var keypadPress = false
  /// The firmware typing is judged for, in place of the analyzer's: the showcase's, with no analyzer.
  private var typingFirmware: String?
  private var status = Status(source: "", note: nil, controllable: false)
  /// Shared in a call, the window often sits behind the call's own window, where App Nap would slow the app down and
  /// the picture would freeze.
  private let activity = ProcessInfo.processInfo.beginActivity(
    options: .userInitiatedAllowingIdleSystemSleep, reason: "Showing the tinySA's screen live")

  private var gifs: GIFController!
  private var bands: BandController!
  /// The analyzer's four traces: the title bar's Trace buttons and View › Traces.
  private var traces: TraceController!
  /// The analyzer's set-up, read and put as recommended (Reset, Trace 1 as it's found, programs' work).
  private var setupKeeper: SetupKeeper!
  /// The panel's RBW, Scan and Gain lines, watched picture by picture (`PanelWatch`).
  private let panelWatch = PanelWatch()
  /// The title bar's Reset: the analyzer set up as recommended.
  private let resetButton = ToolbarButton()
  /// Replay (⌫): the seconds kept, played in the picture's place, then on to the live screen.
  private let replayButton = ToolbarButton()
  private var replay: Replay?
  /// The replay's run so far, for the Mac's log: when it started, the frames shown, the first and last frame's time.
  private var replayRun:
    (began: Date, seconds: TimeInterval, shown: Int, first: Date?, last: Date?, meanwhile: Int, behind: TimeInterval)?
  private static let replayLog = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "replay")
  /// What covers the live picture's graph (a menu, a keypad), and the window's peaks as shown live: kept while a
  /// replay shows other pictures, and shown again as it ends.
  private var liveCover = ScreenState.graph
  /// When the window reads the set-up as the analyzer's screen changes: its menu closed, the graph back after a read
  /// was put off.
  private var setupReads = SetupReads()
  private var livePeaks: PeakHold.State?
  /// How the peaks were shown, for a replay to draw them that way.
  private var peaksShown = PeaksShown(Preferences.peakDisplay)
  /// A set-up under way (Reset, the analyzer found): not asked again meanwhile.
  private var settingUp = false { didSet { gate { $0.settingUp = settingUp } } }
  /// From the analyzer found to the check at launch settled: the found set-up's read and its question go first.
  private var foundSetUpOpen = false { didSet { gate { $0.foundOpen = foundSetUpOpen } } }
  private let startGate = StartGate()
  /// The check at launch was made (or wasn't wanted): once a launch.
  private var setupCheckedThisRun = false
  /// The peaks' look the window had when Trace 1 stopped being live and the peaks went off: they come back when it's
  /// live again, unless Peaks was chosen meanwhile.
  private var peaksOffForTraceOne: PeakDisplay?
  /// Whether Trace 1 was known not to be live as the set-up last changed.
  private var traceOneWasNotLive = false
  /// When Max Decay is hidden or shown (`followDecayRule`): as the person's choices change it, the markers' own
  /// commands putting it right as they come or go, and once what kept it from acting is over (as programs' sessions
  /// end, the tinySA is found, a set-up ends).
  private var decayRule = DecayRule()
  /// The markers' Peaks goes back because the person turned their Trace 2 off at the tinySA: it's left off.
  private var leaveHeldTraceOff = false
  /// A look at the rule asked for: once the settings written together (Peaks' choice and Peak hold) have all changed.
  private var decayRuleDue = false
  /// Max Decay's trace put as the rule has it as the tinySA was first found this launch (`analyzerFound`).
  private var decaySetThisRun = false
  /// Other programs' requests (the command line, scripts, AI agents), through the control socket.
  private var automation: Automation!
  #if !STORE_EDITION
    private var control: ControlServer?
  #endif
  private var otherRecordings: [String] = []
  private let recordButton = ToolbarButton()
  /// ⌥ is down: Stop is Stop & Save.
  private var optionDown = false
  /// The link to the latest GIF, right of Record, once there is one.
  private let lastGIFButton = LastRecordingButton()
  private var lastGIFState = LastGIFState()
  private let pointerButton = ToolbarButton()
  private let penButton = ToolbarButton()
  private let waterfallButton = ToolbarButton()
  /// The side list's button, at the title bar's right: its picture alone, lit while the list shows.
  private let sideListButton = ToolbarButton()
  /// Peak Sounds on or off: a speaker beside Peaks, the same setting as ⌥S and Settings › Peak Sounds.
  private let peakSoundsButton = ToolbarButton()
  private let peaksButton = ToolbarButton()
  /// Beside Peaks while the hold is on.
  private let clearPeaksButton = ToolbarButton()
  /// The Band button, made by the band controller.
  private lazy var bandButton = bands.makeButton()
  /// The peak hold, while it's on: fed each frame by the session.
  /// The window's hold, which passes over pictures with the analyzer's markers on them (their readouts aren't levels).
  private let peakHold: PeakHold = {
    let hold = PeakHold()
    hold.passesOverMarkers = true
    return hold
  }()
  /// Every peak since the app started, listed beside the screen when Settings shows peaks so.
  private let peakList = PeakList()
  /// Keeps the reference level up for a strong signal, for a while (Settings › Recommended Setup › Ref level hold).
  private let referenceHold = ReferenceHold()
  /// The tinySA's input, read off each sweep (its attenuation, External gain and LNA, and the live trace's tops): the
  /// compression warnings, the attenuation check and the attenuation hold work from it.
  private let inputWatch = InputWatch()
  /// The compression warnings: the side list's level column and the message over the input's limit.
  private var inputFlags = InputFlags()
  /// The warnings for programs (`status`, `peaks`), asked from other threads.
  private let inputReport = InputReport()
  /// The message over the input's limit, while it shows.
  private var overLimitAlert: NSAlert?
  /// Keeps AUTO attenuation calm: set by hand to what the signals need, raised at once near compression, lowered after
  /// a quiet spell (Settings › Recommended Setup › Attenuation hold).
  private let attenuationHold = AttenuationHold()
  /// Peaks › Check for tinySA Spurs, while it runs and after: what it found stays in the side list.
  private var spurCheck = SpurCheck()
  /// Whether it runs, for the frames' handlers, and what puts the attenuation back if the app lets go meanwhile.
  private let spurGate = SpurCheck.Gate()
  /// The span its findings are for, and when it last had a sweep.
  private var spurSpan: ClosedRange<Int64>?
  private var spurSwept = Date.distantPast
  /// The tinySA's level unit as the pictures and its own list show it (`UnitWatch`): the reference level hold acts only
  /// in a decibel unit, and the peaks start over in another unit and say it.
  private let unitWatch = UnitWatch()
  /// tinySA Markers holding their peaks on Trace 2: placed by the app, Trace 2's levels let go point by point.
  private lazy var heldMarkers = HeldMarkers(
    session: session, activeMarker: setupKeeper.activeMarker, measureWatch: measureWatch)
  /// MEASURE started or ended in the tinySA's menus, told before the app acts on the markers it reset.
  private let measureWatch = MeasureWatch()
  private lazy var listView: NSHostingView<PeakListView> = {
    let host = NSHostingView(rootView: PeakListView(list: peakList))
    if #available(macOS 13.0, *) { host.sizingOptions = [] }
    return host
  }()
  /// The screen, and the list at its right while it's shown: on one frosted sheet in the app's own look
  /// (`ScreenAndList`), on the system's glass in macOS 26's (`ScreenAndInspector`).
  private lazy var screenAndList: PictureAndList = {
    if ToolbarLook.glass {
      return ScreenAndInspector(screen: view, list: listView, listWidth: peakList.width, forPictures: Self.pictured)
    }
    return ScreenAndList(screen: view, list: listView, listWidth: peakList.width)
  }()
  private var listShown = false
  /// The side list's columns as they widen for a wider value, for the list to take the room from the picture.
  private var listColumns: AnyCancellable?
  private var peakFrames: UUID?
  private var peakSettings: (TimeInterval?, Int)?
  private var keptSeconds = -1

  static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "window")
  static let typingLog = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "typing")

  /// The window seen or covered, the app shown or not, active or not, the display asleep or not, the screen locked or
  /// not: in the Mac's log.
  private func noteVisibility() {
    let seen = window.occlusionState.contains(.visible)
    let shown = NSApp.occlusionState.contains(.visible)
    let asleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
    let locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    Self.log.notice(
      "the window \(seen ? "can be seen" : "is covered or off", privacy: .public), the app \(shown ? "shown" : "hidden", privacy: .public), \(NSApp.isActive ? "active" : "not active", privacy: .public); the display \(asleep ? "asleep" : "awake", privacy: .public), the screen \(locked ? "locked" : "unlocked", privacy: .public)"
    )
    // Nothing drawn that can't be seen: the picture, the peaks' labels and the side list wait, everything else (the
    // peak hold, the sounds, recording, programs) going on. Seen again, each is drawn once as it is then.
    var paused = !Self.neverShown && (window.isMiniaturized || (window.isVisible && !seen) || asleep || locked)
    #if DEBUG
      // The showcase's measure of what drawing costs (TINYSA_SCREEN_SHOWCASE_CPU), with the window as if covered.
      if ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_HIDDEN"] != nil { paused = true }
    #endif
    if paused != view.drawingPaused {
      Self.log.notice("drawing \(paused ? "paused while the window can't be seen" : "again", privacy: .public)")
    }
    view.drawingPaused = paused
    peakList.drawingPaused = paused
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    #if DEBUG
      // Before anything writes there: a check's own folder for the integration files, a stand-in feeder's.
      if let home = ProcessInfo.processInfo.environment["TINYSA_SCREEN_HOME"] {
        Integration.useHome(URL(fileURLWithPath: home))
      }
    #endif
    #if STORE_TRIAL
      StoreTrial.quiet(Preferences.defaults)
    #endif
    #if !STORE_EDITION
      if Preferences.usedBeforePlus() { OldPath.link(to: Bundle.main.bundleURL) }
    #endif
    Preferences.register()
    AppAppearance.apply()  // light, dark or as the Mac is, before a window shows
    MacAppearance.follow()  // for programs' GIFs with the window's theme, asked off the main thread
    Preferences.useFiveMinutes()
    Preferences.useFifteenPeaks()
    Preferences.moveListToSideList()
    NSWindow.allowsAutomaticWindowTabbing = false  // one window: no tab bar items in the menus
    // Whether the window can be seen, as the app starts and as that changes (the Mac's log): a window covered by others,
    // or behind a display asleep or a locked screen, is one the Mac may slow the app down for (App Nap).
    for (name, object) in [
      (NSWindow.didChangeOcclusionStateNotification, window as AnyObject),
      (NSApplication.didChangeOcclusionStateNotification, NSApp as AnyObject),
      (NSApplication.didBecomeActiveNotification, NSApp as AnyObject),
      (NSApplication.didResignActiveNotification, NSApp as AnyObject),
    ] {
      NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.noteVisibility() }
      }
    }
    for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification] {
      NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.noteVisibility() }
      }
    }
    for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
      DistributedNotificationCenter.default().addObserver(
        forName: Notification.Name(name), object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.noteVisibility() }
      }
    }
    DispatchQueue.main.async { [weak self] in self?.noteVisibility() }  // as it starts, its window set up
    // The toolbar asks for its buttons as soon as it is set: they come first.
    gifs = GIFController(recorder: session.recorder, window: window, view: view)
    // Where the window's labels are, for GIFs and the editor's preview to start from (`LabelPlaces`).
    view.labelsNoted = { [session] in session.recorder.noteLabels($0) }
    gifs.drainFrames = { [session] in session.drainFrames() }
    let bandMenu = NSApp.mainMenu?.items.first { $0.submenu?.title == "Band" }?.submenu
    bands = BandController(session: session, view: view, window: window, menuBarMenu: bandMenu)
    bands.quitQuestions = quitQuestions
    // The span the screen's labels say (read by the peak hold), for the picker while a feeder has the analyzer.
    // The hold's reading of the span while it's on (off, a frame taken as it went off may have left a state behind).
    bands.screenSpan = { [weak self] in
      guard Preferences.peakHold else { return nil }
      return self?.peakHold.state?.scale.map { SweepRange(start: $0.start, stop: $0.stop) }
    }
    // The span the analyzer itself gave or was set to, for the Band menu's checkmark beside the screen's.
    bands.analyzerSpan = { [weak self] in self?.setupKeeper?.span }
    bands.locked = { [weak self] in self?.programLock }  // a program holding the analyzer: Set and bands locked
    // A span set: the analyzer's markers drawn on it are waited for a moment before none count as gone.
    bands.spanSet = { [weak self] in self?.markersSettled() }
    let viewMenu = NSApp.mainMenu?.items.first { $0.submenu?.title == "View" }?.submenu
    let tracesMenu = viewMenu?.items.first { $0.title == "Traces" }?.submenu
    setupKeeper = SetupKeeper(session: session)
    AnalyzerInput.shared.set = { [weak self] gain in self?.setExternalGain(gain) }
    // Programs' set-ups hide Max Decay or show it by the settings and the Max Decay button's choice (the window gives
    // its own set-ups its own view), on Trace 3 while the tinySA's markers hold their peaks on Trace 2.
    setupKeeper.hidesDecay = { Preferences.decayHidden }
    setupKeeper.mendsLater = true  // at a good moment (`leaveAMarkerChosen`)
    setupKeeper.keptTrace = { Preferences.keptTrace }
    // A band chosen while the tinySA is in MULTI BAND (MEASURE › HARMONIC leaves it on) would have no effect: MULTI
    // BAND is turned off first, as Reset does, when the latest picture's panel says it's on. Left on where its button's
    // place isn't known (another firmware), that's said in place of the band.
    let multiBandKeeper: SetupKeeper = setupKeeper
    let pictures = session.recorder
    bands.prepareSpan = {
      guard let latest = pictures.latestSnapshot(), AnalyzerSetup.panel(on: latest.snapshot)?.multiBand == true else {
        return nil
      }
      return multiBandKeeper.setUp([.multiBand], fresh: true, for: "a band chosen in MULTI BAND").multiBandLeftOn
    }
    setupKeeper.onChange = { [weak self] _ in DispatchQueue.main.async { self?.setupChanged() } }
    // A program's commands changed it in a way not followed: read again soon (at most every 3 s).
    setupKeeper.onMayHaveChanged = { [weak self] in DispatchQueue.main.async { self?.readSetupSoon() } }
    // A span set: AUTO's RBW and the sweep's time it leaves, read between sweeps once it's drawn. A sweep's time that
    // may be the tinySA's estimate too.
    setupKeeper.onReadingsLost = { [weak self] in
      DispatchQueue.main.async {
        self?.panelRereads.spanSet()
        self?.panelRereadLater(after: 1.5)
      }
    }
    // A read or a set-up put off while the analyzer waits on its screen (its Version screen, a keypad): read once the
    // graph is back.
    setupKeeper.onPutOff = { [weak self] in DispatchQueue.main.async { self?.setupReads.readWasPutOff() } }
    setupKeeper.onMarkerList = { [weak self] reply, asked, span in
      DispatchQueue.main.async { self?.markersListed(reply, asked: asked, span: span) }
    }
    traces = TraceController(session: session, keeper: setupKeeper, view: view, menuBarMenu: tracesMenu)
    traces.locked = { [weak self] in self?.programLock }
    // Trace 2 while the analyzer's own markers hold their peaks on it, which the app took for them (Trace 3 from before
    // 1.7.0, until it's moved).
    traces.keptTrace = { Preferences.keptTrace }
    traces.onReset = { [weak self] in self?.resetSetup(nil) }
    // Programs' sessions at work: the window's reads wait for them to end (a read cuts the sweeps they read).
    traces.deferRead = { [weak self] in
      guard let self, !(self.automation?.sessions.all.isEmpty ?? true) else { return false }
      self.setupReadAfterSessions = true
      return true
    }
    traces.onMakeTraceOneLive = { [weak self] in self?.makeTraceOneLive(then: nil) }
    traces.decayButton.target = self
    traces.decayButton.action = #selector(toggleMaxDecay(_:))
    gifs.onChange = { [weak self] in
      guard let self else { return }
      self.updateGIFControls()
      self.automation?.editing = self.gifs.editorCount  // for status: quitting saves what an editor shows
      // The person recording: programs' changes to the analyzer wait meanwhile (but for sessions already at work).
      if self.gifs.isRecording != (self.automation?.sessions.personRecordingSince != nil) {
        self.automation?.sessions.personRecordingSince = self.gifs.isRecording ? Date() : nil
      }
    }
    gifs.onMade = { [weak self] url in self?.showLastGIF(url) }
    gifs.onMaking = { [weak self] what in self?.makingChanged(what) }
    NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
      self?.modifiersChanged(event.modifierFlags)
      return event
    }
    lastGIFButton.target = self
    lastGIFButton.action = #selector(openLastGIF(_:))
    lastGIFButton.alternateMenu = { [weak self] in self?.lastRecordingMenu() }
    setUpRecordingPreview()
    setUpToolbarButton(recordButton, "Record", symbol: "record.circle", action: #selector(toggleRecording(_:)))
    setUpToolbarButton(pointerButton, "Pointer", symbol: "cursorarrow.rays", action: #selector(togglePointer(_:)))
    setUpToolbarButton(penButton, "Pen", symbol: "pencil.tip", action: #selector(togglePen(_:)))
    setUpToolbarButton(waterfallButton, "Waterfall", symbol: "water.waves", action: #selector(toggleWaterfall(_:)))
    setUpToolbarButton(resetButton, "Reset", symbol: "arrow.counterclockwise", action: #selector(resetSetup(_:)))
    setUpToolbarButton(replayButton, "Replay", symbol: "backward", action: #selector(toggleReplay(_:)))
    updateReplayButton()
    resetButton.toolTip = Shortcut.tip(.reset, TraceController.resetTip + " Shows what changed.")
    setUpToolbarButton(peaksButton, "Peaks", symbol: "chart.xyaxis.line", action: #selector(showPeaksMenu(_:)))
    peaksButton.menuOnPress = Self.peaksMenu()
    peaksButton.setAccessibilityRole(.popUpButton)
    peaksButton.setAccessibilityLabel("Peaks")  // not its picture's name when it shows the picture alone
    peaksButton.toolTip = Shortcut.tip(
      [(.peakHold, "Turns Peak hold on or off")], "Shows held peaks as labels or in a box, and lists them beside the screen with Side List. Click a peak on the screen to give it a custom label.")
    setUpToolbarButton(clearPeaksButton, "Clear Peaks", symbol: "eraser", action: #selector(clearPeakHold(_:)))
    if ToolbarLook.glass { clearPeaksButton.isHidden = true }  // a segment beside Peaks' only while the hold is on
    clearPeaksButton.toolTip = Shortcut.tip(.clearPeaks, Self.clearPeaksTip)
    // A span set (the Band menu, Custom Span, a program's sweep): the new labels read every sweep until read.
    // Zero span (start and stop the same) has a time axis, no frequencies to read.
    // The RBW and sweep time are the new span's to read, too.
    session.spanSet = { [weak self, weak hold = peakHold, weak keeper = setupKeeper] span in
      hold?.readLabelsSoon(timeAxis: span.start == span.stop)
      DispatchQueue.main.async { self?.spansForHold.set(span) }
      keeper?.spanSet()
    }
    peakHold.onChange = { [weak self] state, frame in
      // When the hold had it: GIFs draw it from then. A frame's own time when a frame changed it (a feeder's picture
      // is dated when the analyzer drew it, before the app has it), so the GIF has it from that frame, not the next.
      let moment = frame ?? Date()
      DispatchQueue.main.async { self?.peaksChanged(state, at: moment) }
    }
    setUpToolbarButton(sideListButton, "Side List", symbol: "sidebar.right", action: #selector(toggleSideList(_:)))
    setUpToolbarButton(
      peakSoundsButton, "Peak Sounds", symbol: "speaker.wave.2", action: #selector(togglePeakSounds(_:)))
    peakSoundsButton.toolTip = Shortcut.tip(.peakSounds, SettingsView.peakSoundsTip + ".")
    // Icons alone, filled while on.
    for button in [pointerButton, penButton, sideListButton, peakSoundsButton] {
      button.setButtonType(.pushOnPushOff)
      button.imagePosition = .imageOnly
      button.setAccessibilityLabel(button.title)
    }
    waterfallButton.setButtonType(.pushOnPushOff)  // its words beside its picture, in an outline, as Max Decay's
    sideListButton.toolTip = Shortcut.tip(.sideList, Self.sideListTip)
    updatePeakSoundsButton()
    pointerButton.toolTip = Shortcut.tip(
      [(.pointer, "Turns the pointer on or off"), (.escape, "Turns it off")],
      "Shows a red dot that follows the mouse over the picture, for people watching in a call.")
    penButton.toolTip = Shortcut.tip(
      [(.pen, "Turns the pen on or off"), (.escape, "Turns it off")],
      "Draws on the picture. Strokes fade after a few seconds.")
    view.onEscape = { [weak self] in self?.escape(nil) }
    showTitle()
    updateSubtitle()
    if let inspector = screenAndList as? ScreenAndInspector {
      // The content under the title bar, on the system's glass from edge to edge (`ScreenAndInspector`); no line
      // under the title bar.
      window.titlebarAppearsTransparent = true
      window.titlebarSeparatorStyle = .none
      // A window takes its content view controller's size, next to nothing here: its frame stays as it is.
      let frame = window.frame
      window.contentViewController = inspector.windowContent
      window.setFrame(frame, display: false)
      if inspector.frosted {
        // The picture's black clear over the glass, and the window dark whatever the Mac's appearance, since the
        // traces and the title are read against what's behind.
        view.blackIsClear = true
        window.appearance = NSAppearance(named: .darkAqua)
      }
    } else if let content = screenAndList as? NSView {
      window.contentView = content
      // The frost under the picture shows through its black, and through what's nearly black.
      view.blackFloor = Frost.blackFloor
      view.blackIsClear = true
    }
    peakList.onHover = { [weak self] entry in
      self?.hoveredRow = entry?.id
      self?.ringRows()
    }
    // Rows highlighted in the list, or the highlight gone: their peaks ringed on the picture, or no longer.
    highlightWatch = peakList.$highlighted.removeDuplicates().sink { [weak self] rows in
      self?.ringRows(highlighted: rows)
    }
    peakList.onSave = { [weak self] in self?.savePeakList() }
    // As the columns widen, or scroll bars come to take room beside the rows (a mouse plugged in) or go.
    listColumns = peakList.$columns.dropFirst().map { _ in () }
      .merge(
        with: NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)
          .map { _ in () }
      )
      .receive(on: RunLoop.main).sink { [weak self] in
        guard let self else { return }
        self.peakList.objectWillChange.send()
        self.showList(self.listShown)
      }
    peakList.onSaveRows = { [weak self] rows in self?.savePeakRows(rows) }
    peakList.onPause = { [weak self] in self?.togglePausePeaks(nil) }
    // The side list's markers, once a second while it shows them or Peak sounds play for them: those on the tinySA, as
    // its own list gives them.
    Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.peakList.source == .markers, self.listShown || Preferences.peakSounds else { return }
        self.updateMarkerRows()
        if self.markerRowsWanted { self.ringRows() }
      }
    }
    // The side list as it was, before the window's frame is put back as it was saved (with the list or without), so
    // showing it doesn't widen the window again.
    listShown = Preferences.sideList
    screenAndList.listShown = listShown
    view.sides = .window(list: listShown ? peakList.sideRoom : 0)
    updateWindowShape()
    window.collectionBehavior.insert(.fullScreenPrimary)
    window.isReleasedWhenClosed = false
    let toolbar = NSToolbar(identifier: "tinySA Screen")
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    toolbar.allowsUserCustomization = false
    // No menu of the toolbar's own (Icon and Text, Icon Only, Text Only), and no display mode kept from one: the
    // buttons show their words or not as the window has room (`ToolbarFit`). macOS 15 has a switch for the menu,
    // and on every version `MainWindow` lets no right-click reach the toolbar's own room.
    toolbar.autosavesConfiguration = false
    Preferences.defaults.removeObject(forKey: "NSToolbar Configuration tinySA Screen")
    if #available(macOS 15.0, *) { toolbar.allowsDisplayModeCustomization = false }
    window.toolbar = toolbar
    toolbar.displayMode = .iconOnly  // whatever a version before this one left saved
    if ToolbarLook.glass {
      // macOS 26's look: the toolbar at the system's own height, as Finder's and Notes', the subtitle under the title.
      window.toolbarStyle = .unified
    } else {
      window.toolbarStyle = .unifiedCompact
      // The title bar clear, no line under it: the window's content runs under it (`.fullSizeContentView`), so the
      // frosted sheet under the picture and the side list carries on behind the toolbar (`ScreenAndList`).
      window.titlebarAppearsTransparent = true
      window.titlebarSeparatorStyle = .none
      window.backgroundColor = Look.window
      // A clear title bar leaves a double-click on its empty room to the content, which here is a frosted sheet:
      // the title bar handles it itself, as it did before it was clear. AppKit's switch for that isn't public, so in
      // the store edition the window does it.
      #if STORE_EDITION
        window.handlesTitleBarDoubleClick = true
      #else
        TitleBarDoubleClick.handledByTitleBar(of: window)
      #endif
    }
    updateWindowShape()  // the title bar as tall as it is with the toolbar in it
    if !window.setFrameUsingName("tinySA Screen") {
      // The first time: the picture at twice the analyzer's size, beside its margins and below the title bar.
      window.setSizeBelowBar(NSSize(width: 960 + besidePicture, height: 640))
      window.center()
    }
    window.setFrameAutosaveName("tinySA Screen")
    // On the screen it was on, which AppKit's own saved frame doesn't always find (`WindowPlace`).
    if !Self.neverShown { WindowPlace.restore(window) }
    // A resize by the person: their width stands, nothing is put back after a widening.
    NotificationCenter.default.addObserver(forName: NSWindow.didEndLiveResizeNotification, object: window, queue: .main) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.widenedFrom = nil }
    }
    for name in [NSWindow.didMoveNotification, NSWindow.didEndLiveResizeNotification, NSWindow.willCloseNotification] {
      NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.savePlace() }
      }
    }
    window.delegate = self
    // The title bar's buttons give way as the window narrows, and come back as it widens.
    NotificationCenter.default.addObserver(
      forName: NSWindow.didResizeNotification, object: window, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        // Any size but the toolbar's own widening or narrowing back (a zoom, a tiling, a window manager's) stands
        // as the person's, as a drag does: nothing is put back after it.
        if self.window.frame.width != self.toolbarSetWidth { self.widenedFrom = nil }
        self.fitToolbarSoon()
        // Its place saved once the size settles, whoever resized it: a size alone wasn't, and a force quit or a crash
        // restored the size from before (673 points for a window 700 wide).
        self.placeSave?.cancel()
        let save = DispatchWorkItem { [weak self] in self?.savePlace() }
        self.placeSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: save)
      }
    }
    restoreLastRecording()
    ToolbarButton.widthChanged = { [weak self] in
      guard let self, self.fitting == 0, self.window.toolbar != nil, Date() >= self.refitsHeldUntil else { return }
      self.fitAsks += 1
      guard !self.fitQueued else { return }
      self.fitQueued = true
      DispatchQueue.main.async { [weak self] in
        self?.fitQueued = false
        self?.fitToolbar()
      }
    }
    fitToolbarSoon()
    updateWindowLevel()
    for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(updateWindowLevel), name: name, object: nil)
      NotificationCenter.default.addObserver(self, selector: #selector(activeChanged), name: name, object: nil)
    }
    // The toolbar bright in front, dimmer behind.
    for name in [NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(frontChanged), name: name, object: window)
    }
    if Self.neverShown {
      // Drawn for the README's pictures without coming up on the screen (Showcase).
    } else if Self.openedInBackground {
      window.orderFrontRegardless()  // opened by a program (--show): shown, the focus left where it is
    } else {
      window.makeKeyAndOrderFront(nil)
    }
    view.onTap = { [weak self] x, y, released in
      guard let self else { return }
      // A program holding the analyzer: clicks don't reach it (a tap could open a menu and stall its sweeps).
      if let lock = self.programLock {
        if !released { self.view.flash(lock) } else { self.touchEnded() }
        return
      }
      self.stopEscape()  // a click takes the analyzer's screen back
      // Nothing is typed on the tinySA's touch calibration screen, where a click would save a wrong calibration.
      switch released ? self.clicks.release(x: x, y: y) : self.clicks.press() {
      case .send:
        if released {
          self.session.release(x: x, y: y)
          self.touchIsDown = false
          if self.markerDragging {
            self.markerDragging = false
            self.markerLetGo(at: x)
          }
        } else {
          self.session.touch(x: x, y: y)
          // A touch going down (not one moving): a marker's drag when it's where a press picked one up.
          if !self.touchIsDown {
            self.touchIsDown = true
            self.markerDragging = self.markerPress.map { $0.x == x && $0.y == y } ?? false
            self.markerPress = nil
          }
        }
      case .refuse(let why):
        self.view.flash(why, for: 5)
        if released { self.touchEnded() }
      case .drop:
        if released { self.touchEnded() }
      }
    }
    view.onUntappable = { [weak self] in self?.untappable() }
    view.routePress = { [weak self] x, y, activating in self?.routePress(x, y, activating: activating) ?? .now }
    view.replaying = { [weak self] in self?.replay != nil }
    view.onLabelClick = { [weak self] x, y in self?.labelByHand(x, y) }
    view.onPlainClick = { [weak self] x, y in self?.plainClickLabels(x, y) ?? false }
    view.clickLabels = { [weak self] x, y, command in self?.clickLabels(x, y, command: command) ?? false }
    setUpTyping()
    // A click on a replay ends it: the picture isn't the analyzer's now (the view keeps the rest of that click).
    view.stopsReplay = { [weak self] in
      guard let replay = self?.replay else { return false }
      replay.stop()
      return true
    }
    // The start frequency under the graph: the span picker, not the analyzer's keypad (⌥ for the keypad all the same).
    // A click on the tinySA's number keypad once a value is typed for it: the window's (`KeypadTyping`).
    view.claimsPress = { [weak self] x, y in
      guard let self, self.replay == nil else { return nil }
      self.keypadPress = self.keypadClick(x, y)
      if self.keypadPress { return "the keypad's typed value" }
      return self.opensCustomSpan(x, y) ? "Custom Span" : nil
    }
    view.onClaimedClick = { [weak self] in
      guard let self else { return }
      if self.keypadPress {
        self.keypadPress = false
      } else {
        self.bands.chooseSpan(nil)  // its Set locked while a program holds
      }
    }
    // The level unit, first of all each picture: a change reaches the reference level hold and the peaks before they
    // read the picture's levels. Its name from the tinySA's own list (`trace`), asked between drawings.
    let units = unitWatch
    let reference = referenceHold
    let windowPeaks = peakHold
    let markers = heldMarkers
    let setUpFirst = startGate
    units.mayList = { !setUpFirst.waiting }  // the found set-up's read lists it first
    units.wantsListing = { [session] in
      session.between(["trace"]) { result in
        guard case .success(let replies) = result, let reply = replies.first else { return }
        units.listed(AnalyzerSetup.unit(from: reply).flatMap(LevelUnit.init(listed:)))
      }
    }
    units.onChange = { unit in
      windowPeaks.unit = unit
      markers.unitIs(unit)
      reference.unitChanged(to: unit)
      Self.log.notice("The tinySA's level unit: \(unit?.name ?? "not known yet", privacy: .public)")
    }
    reference.unit = { units.unit }
    _ = session.onFrame { snapshot, time in units.seen(snapshot, at: time) }
    // Minutes behind, the Mac let pictures go: said in the window, since their peaks and their place in a recording are
    // lost.
    session.onFramesLetGo = { [weak self] count in
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self?.view.flash(
            "The Mac is too busy to keep up. \(count) pictures were skipped for the peaks and recordings.", for: 6)
        }
      }
    }
    #if !STORE_EDITION
      // A feeding program left out a click it got too late to type on the analyzer: said, as for other clicks that
      // can't reach it.
      session.onClicksDropped = { [weak self] feeder in
        DispatchQueue.main.async {
          MainActor.assumeIsolated {
            self?.view.flash("\(feeder) got a click too late to pass on to the tinySA, so it was left out. Click again.")
          }
        }
      }
    #endif
    // What covers the analyzer's graph in each picture (its keypad, a menu), for the peak hold not to be drawn over it.
    let keeper: SetupKeeper = setupKeeper  // made above
    let panelWatch = self.panelWatch
    let measureWatch = self.measureWatch
    measureWatch.onRead = { [weak self, heldMarkers] measurement in
      heldMarkers.measurementIs(measurement)
      keeper.measurementRead(measurement)
      DispatchQueue.main.async { self?.measurementTold(measurement) }
    }
    _ = session.onFrame { [weak self] snapshot, time in
      let cover = ScreenState.of(snapshot)
      keeper.activeMarker.seen(cover)
      measureWatch.picture(snapshot, cover: cover)
      let waterfall = Waterfall.on(snapshot)
      // Trace 1 frozen at the analyzer (TRACE › FREEZE), which its console can't tell: seen from the graph itself.
      if cover == .graph { keeper.traceSeen(snapshot, at: time) }
      // The panel's RBW, Scan or Gain changed (another span on AUTO, the analyzer's menu, a program): read again.
      if cover == .graph, panelWatch.changed(snapshot) {
        DispatchQueue.main.async { self?.panelChanged(snapshot) }
      }
      // Beside the analyzer's menu too, where the graph still shows (and the app's hold is drawn); not under a keypad.
      let markers = !cover.isKeypad && AnalyzerMarkers.shown(on: snapshot, menuOpen: cover == .menu)
      let ultra = snapshot.width == 480 && snapshot.height == 320  // where markers are told for sure
      // A screen with no graph on it is one that isn't known (`other`): the touch calibration screen is one of them.
      let calibrating = cover == .other && ScreenState.touchCalibration(snapshot) != nil
      DispatchQueue.main.async {
        guard let self else { return }
        // The touch calibration screen gone: a release kept back while it showed is typed now.
        if let late = self.clicks.picture(calibrating: calibrating) { self.session.release(x: late.x, y: late.y) }
        // The analyzer's own menu closed (TRACE may have been used there), or the graph back after the set-up made as
        // the analyzer was found, or a read, was put off while it waited on its screen (CONFIG › VERSION, a keypad).
        switch self.setupReads.picture(cover) {
        case .found?:
          if self.traces.available { self.analyzerFound() }
        case .read(let why)?:
          self.setupKeeper.mayHaveChanged()
          self.traces.read(for: why)
        case nil:
          break
        }
        self.liveCover = cover
        self.typing.picture(snapshot, cover: cover)
        self.heldKeysPicture(snapshot, cover: cover)
        if self.replay == nil { self.view.cover = cover }
        self.waterfallSeen(waterfall, at: time)
        if let waterfall { self.setupKeeper.waterfallSeen(waterfall) }
        // The analyzer's own markers count only where the app can turn them off (a tinySA Ultra on USB, a feeder that
        // follows the window's choice or lends the analyzer): elsewhere the Peaks menu would go back and forth. The
        // app's peaks step aside while they show all the same (`markersInTheWay`), on a tinySA Ultra's screen where it
        // can't turn them off; this runs before the peak hold hears of the same picture.
        let counts = self.status.instrument != .nanoVNA && self.ownMarkersAvailable
        self.markersOnScreen = markers && self.status.instrument != .nanoVNA && (counts || ultra)
        // An "off" still to send, judged with this picture (a keypad that kept it from the analyzer closed, say; the
        // markers gone already, a feeder having turned them off).
        self.sendPendingOff(keypad: cover.isKeypad)
        if cover == .graph, !snapshot.levelsMayBeStale { self.leaveAMarkerChosen() }
        if self.markersOnScreen, !counts { self.markersNotOurs() }
        if counts {
          self.analyzerMarkersShown(markers)
        } else {
          self.markersSeen.startOver()
        }
        // The analyzer's markers chosen, and none on its graph: deleted there, and the Peaks menu goes back.
        self.ownMarkersGone(markers, cover: cover, ultra: ultra)
      }
    }
    LabelCache.enabled = true  // labels read before, by an earlier run or a command, known at once
    TextRecognition.warmUp()
    preferencesChanged()
    NotificationCenter.default.addObserver(
      self, selector: #selector(preferencesChanged), name: UserDefaults.didChangeNotification, object: nil)
    #if DEBUG
      // The title bar at every width, its buttons giving way and coming back, checked: toolbarSweep.
      if let screen = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_TOOLBAR"] {
        toolbarSweep(screen: URL(fileURLWithPath: screen))
        return
      }
      // A peak labelled by hand beside the rule's, pictured: handLabelShowcase.
      if let screen = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_HAND"] {
        handLabelShowcase(screen: URL(fileURLWithPath: screen))
        return
      }
      // Real frames replayed through the window, pictured for the README: Showcase.window.
      if let frames = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE"] {
        // As a release names itself.
        if let title = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_TITLE"] { titleText = title }
        Showcase.window(
          window, frames: URL(fileURLWithPath: frames),
          show: { [weak self] image in
            guard let self else { return }
            self.session(self.session, show: image)
            // Its waterfall, as the session's frame handler judges each picture: Waterfall's button shows it.
            if let screen = Snapshot(image) {
              self.waterfallSeen(Waterfall.on(screen), at: Date())
              // What covers the graph in this frame (the tinySA's menu, a keypad), as a session's frames say it:
              // the hold isn't drawn over it.
              self.liveCover = ScreenState.of(screen)
              self.view.cover = self.liveCover
            }
            // The tinySA's markers ringed as the side list's rows would have them
            // (TINYSA_SCREEN_SHOWCASE_MARKERS=3: the first three the picture shows), each at its point.
            if Showcase.markersAsked != nil { self.ringRows() }
          },
          made: { [weak self] url in self?.showLastGIF(url) },
          peaks: { [weak self] state in
            self?.peaksChanged(state)
            // Rows highlighted and one hovered (TINYSA_SCREEN_SHOWCASE_HIGHLIGHT=3,5), as a drag and the pointer
            // leave them: their peaks ringed.
            if let self, let asked = Showcase.highlightAsked {
              let rows = self.peakList.rows
              self.peakList.highlighted = rows.prefix(asked.rows).map(\.id)
              self.hoveredRow = asked.hovered.flatMap { $0 < rows.count ? rows[$0].id : nil }
              self.ringRows()
            }
          },
          say: { [weak self] note in self?.view.say(note) },
          toolbar: { [weak self] in (self?.toolbarReport() ?? "") + (self?.settleReport() ?? "") + (self?.pressReport() ?? "")
              + (Showcase.onScreen == nil ? self?.barReport() ?? "" : "")
          },
          status: { [weak self] status in
            // The window's alone: told the session's way, the window would look for the analyzer and set it up.
            self?.status = status
            self?.updateWaterfallButton()
            // The Trace buttons as with these traces on (TINYSA_SCREEN_SHOWCASE_TRACES=1,2): Trace 1 live and the
            // others in Max Decay, so Max Decay's button is on with Trace 2.
            if let shown = Showcase.tracesShown {
              self?.traces.status = status
              self?.traces.pictured = AnalyzerTraces.State(
                (1...AnalyzerTraces.count).map { .init(on: shown.contains($0), mode: $0 == 1 ? .live : .maxDecay) })
            }
            // New rows' marks only where asked (TINYSA_SCREEN_SHOWCASE_NEW): in a saved picture they'd say "new" to
            // no one.
            self?.peakList.marksShown = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_NEW"] != nil
            // The peaks as paused (TINYSA_SCREEN_SHOWCASE_PAUSED): the side list's header as while paused.
            if Showcase.pausedAsked {
              self?.peakHold.paused = true
              self?.peakList.paused = true
            }
          },
          type: { [weak self] event in
            // A key typed on the picture as it shows now (no session judges the frames here), as with v1.4-345.
            guard let self, let screen = self.image.flatMap(Snapshot.init) else { return }
            self.typingFirmware = "v1.4-345"
            self.liveCover = ScreenState.of(screen)
            self.view.cover = self.liveCover
            print("typed \(event.characters ?? ""): \(self.keypadKey(event) ? "the keypad's" : "the window's")")
          },
          glow: { [weak self] level in
            // Last recording at a level of its glow, for its pictures (TINYSA_SCREEN_SHOWCASE_GLOW).
            self?.lastGIFButton.endAttention()
            self?.lastGIFButton.show(glow: level)
          },
          making: { [weak self] what in self?.makingChanged(what) },
          connect: { [weak self] step in
            // The scene for no tinySA, for its pictures (TINYSA_SCREEN_SHOWCASE_CONNECT), begun and ended as the
            // session has it: nothing found, and a picture come.
            guard let self else { return }
            switch step {
            case .none:
              self.session(self.session, status: Status(source: "", note: Status.notFound, why: "usb", controllable: false))
            case .at(let moment):
              self.view.connectScene?.standsAt = moment
              self.view.connectScene?.layoutSubtreeIfNeeded()
            case .found:
              if let image = self.image { self.session(self.session, show: image) }
              self.session(self.session, status: Status(source: "tinySA Ultra", note: nil, controllable: false))
            }
            print("connect \(step): the scene \(self.view.connectScene == nil ? "isn't there" : "shows")")
          },
          peakRowsCount: { [weak self] in self?.peakList.rowCount ?? 0 })
        return
      }
      // The window alone, pictured, without the analyzer or the control socket: EditorDemo.window.
      #if !STORE_EDITION
        // A program holding the analyzer, pictured: the subtitle, the locks, Keep and Take Back (programDemo).
        if let screen = ProcessInfo.processInfo.environment["TINYSA_SCREEN_PROGRAM_DEMO"] {
          programDemo(screen: URL(fileURLWithPath: screen))
          return
        }
      #endif
      if let screen = ProcessInfo.processInfo.environment["TINYSA_SCREEN_WINDOW_DEMO"] {
        EditorDemo.window(
          window, screen: URL(fileURLWithPath: screen),
          show: { [weak self] image in self.map { $0.session($0.session, show: image) } },
          made: { [weak self] url in self?.showLastGIF(url) },
          peaks: { [weak self] state in self?.peaksChanged(state) },
          ring: { [weak self] number in
            self?.view.highlightedPeaks = number.map { [PeakOverlay.Ring(number: $0)] } ?? []
          })
        return
      }
    #endif
    startControl(listening: false)
    startReferenceHold()
    startInputWatch()
    #if STORE_TRIAL
      StoreTrial.run(automation, window: window)
    #elseif !STORE_EDITION
      startListening()
    #endif
    session.delegate = self
    session.start()
    #if DEBUG && !STORE_EDITION
      if let out = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LIVE_CHECK"] {
        liveCheck(out: URL(fileURLWithPath: out))
      }
      if let out = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LIVE_FED_CHECK"] {
        liveFedCheck(out: URL(fileURLWithPath: out))
      }
      if let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_QUIT_CHECK"] {
        quitCheck(URL(fileURLWithPath: folder))
      }
    #endif
    if !Self.openedInBackground {
      if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
    }
  }

  /// Opened by a program (`--show`, TINYSA_SCREEN_BACKGROUND set): the window shown without taking the focus.
  #if STORE_EDITION
    static let openedInBackground = false
  #else
    static let openedInBackground = ProcessInfo.processInfo.environment["TINYSA_SCREEN_BACKGROUND"] != nil
  #endif
  /// The window drawn for the README's pictures, never shown (Showcase, in debug builds only): not while the showcase
  /// is asked onto the screen (`Showcase.onScreen`).
  static var pictured: Bool {
    #if DEBUG
      Showcase.windowAsked && Showcase.onScreen == nil
    #else
      false
    #endif
  }
  /// The window drawn for the README's pictures or the title bar's check, never shown (Showcase, in debug builds only).
  static var neverShown: Bool {
    #if DEBUG
      pictured || Showcase.toolbarAsked
    #else
      false
    #endif
  }
  /// The person turned to a window a program opened (clicked it, switched to it): a program's `close` leaves it open.
  private var personTurnedToWindow = false

  func windowDidBecomeKey(_ notification: Notification) {
    if notification.object as? NSWindow === window, Self.openedInBackground { personTurnedToWindow = true }
  }

  /// Why the window's controls that would reach the analyzer are locked: a program holds it (its name and purpose).
  /// None does in the store edition (`Edition`).
  var programLock: String? {
    #if STORE_EDITION
      return nil
    #else
      guard let holder = automation?.sessions.holder else { return nil }
      return "\(holder.name) is using the tinySA" + (holder.purpose.map { " (\($0))" } ?? "")
        + ". To take it back, choose View › Take the tinySA Back…"
    #endif
  }

  #if !STORE_EDITION
    /// View › Take the tinySA Back…: asks the program holding the analyzer to let go (an event in its session, which lets
    /// go at its next safe point); a minute later, if it hasn't, ends its hold. Each confirmed first.
    @objc func takeBack(_ sender: Any?) {
      guard let holder = automation.sessions.holder else { return }
      let purpose = holder.purpose.map { " (\($0))" } ?? ""
      let alert = NSAlert()
      if let wanted = holder.wanted, Date().timeIntervalSince(wanted) >= 60 {
        alert.messageText = "End \(holder.name)'s hold on the tinySA?"
        alert.informativeText =
          "\(holder.name) was asked to release the tinySA \(Int(Date().timeIntervalSince(wanted))) seconds ago and is "
          + "still using it\(purpose). Ending its hold stops its work on the tinySA and runs its closing commands."
        alert.addButton(withTitle: "End Hold")
      } else if holder.wanted != nil {
        view.flash("Already asked \(holder.name) to release the tinySA. If it hasn't within a minute, you can end its hold.")
        return
      } else {
        alert.messageText = "Ask \(holder.name) to release the tinySA?"
        alert.informativeText =
          "\(holder.name) is using the tinySA\(purpose). It releases the tinySA at its next safe point. If it hasn't "
          + "within a minute, you can end its hold."
        alert.addButton(withTitle: "Ask to Release")
      }
      alert.addButton(withTitle: "Cancel")
      quitQuestions.showing(alert, .change("Take the tinySA Back's question"), on: window)
      alert.beginSheetModal(for: window) { [weak self] response in
        self?.quitQuestions.answered(alert)
        guard let self, response == .alertFirstButtonReturn else { return }
        if holder.wanted == nil {
          self.automation.sessions.askHolderToLetGo()
        } else if let ended = self.automation.sessions.endHold(), !ended.onEnd.isEmpty {
          // Its end commands, as its session's end would send them (checked when it left them).
          let session = self.session
          DispatchQueue.global(qos: .userInitiated).async { _ = session.console(ended.onEnd) }
        }
      }
    }

    /// View › Keep the tinySA to Myself: programs' changes to the analyzer wait while it's on (a call, the person's own
    /// recording); what only looks at it goes on.
    @objc func toggleKeep(_ sender: Any?) {
      automation.sessions.keptByPerson.toggle()
    }
  #endif

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  /// The app's one window closed (Settings may still be open): the app quits, letting go of the analyzer.
  func windowWillClose(_ notification: Notification) {
    if notification.object as? NSWindow === window { NSApp.terminate(nil) }
  }

  /// Quitting was agreed to (asked about a program's session, or a program closed the window): not asked again.
  private var quitAgreed = false

  /// Closing the window quits the app: while programs use the tinySA through it, asked first.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard sender === window, !quitAgreed, let question = quitQuestion() else { return true }
    quitQuestions.showing(question, .closing, on: window)
    question.beginSheetModal(for: window) { [weak self] response in
      self?.quitQuestions.answered(question)
      guard let self, response == .alertFirstButtonReturn else { return }
      self.quitAgreed = true
      self.window.close()
    }
    return false
  }

  #if DEBUG && !STORE_EDITION
    /// For a check of quitting during a program's session, without the person: once `folder`/quit appears, the app is
    /// asked to quit; the question it shows is written to `folder`/question.txt (none: "no question") and answered
    /// Quit, as the person would.
    /// Timers in the common modes, as the person's ⌘Q and click are events: quitting asked from a main-queue block would
    /// hold that queue through AppKit's wait for the answer.
    private func quitCheck(_ folder: URL) {
      let trigger = folder.appendingPathComponent("quit")
      func every(_ seconds: TimeInterval, _ body: @escaping @MainActor (Timer) -> Void) {
        let timer = Timer(timeInterval: seconds, repeats: true) { timer in MainActor.assumeIsolated { body(timer) } }
        RunLoop.main.add(timer, forMode: .common)
      }
      every(0.2) { [weak self] timer in
        guard let self, FileManager.default.fileExists(atPath: trigger.path) else { return }
        timer.invalidate()
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
        every(1) { [weak self] answer in
          answer.invalidate()
          guard let self else { return }
          let said = self.shownQuestion.map { "\($0.messageText)\n\($0.informativeText)" } ?? "no question"
          try? said.write(to: folder.appendingPathComponent("question.txt"), atomically: true, encoding: .utf8)
          if let sheet = self.window.attachedSheet { self.window.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
        }
      }
      // A question shown as the person's menu shows it, once `folder`/show names it, and a quit as ⌘Q asks it once
      // `folder`/terminate appears (nothing answered here: what a quit settles is the app's own doing).
      every(0.2) { [weak self] timer in
        guard let self,
          let what = try? String(contentsOf: folder.appendingPathComponent("show"), encoding: .utf8)
        else { return }
        timer.invalidate()
        switch what.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "take-back": self.takeBack(nil)
        case "save-band": NSApp.sendAction(Selector(("saveCurrentSpan:")), to: self.bands, from: nil)
        case "close": self.window.performClose(nil)
        default: break
        }
        every(1.5) { [weak self] said in
          said.invalidate()
          guard let self else { return }
          let sheet = self.window.attachedSheet.map { _ in "a sheet open" } ?? "no sheet"
          let asked = what.trimmingCharacters(in: .whitespacesAndNewlines)
          Self.log.notice("check: \(asked, privacy: .public) asked, \(sheet, privacy: .public)")
        }
      }
      every(0.2) { timer in
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("terminate").path) else { return }
        timer.invalidate()
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
      }
      // Don't ask again ticked on the window's sheet, as the person would, once `folder`/tick appears.
      every(0.2) { [weak self] timer in
        guard let self, FileManager.default.fileExists(atPath: folder.appendingPathComponent("tick").path),
          let sheet = self.window.attachedSheet
        else { return }
        timer.invalidate()
        @MainActor func buttons(_ view: NSView) -> [NSButton] {
          ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap(buttons)
        }
        let box = sheet.contentView.map(buttons)?.first { $0.title == "Don't ask again" }
        box?.state = .on
        Self.log.notice("check: Don't ask again \(box == nil ? "not found" : "ticked", privacy: .public)")
      }
      // The window's sheet answered as the person would, once `folder`/answer names the button: "first" or "second".
      every(0.2) { [weak self] timer in
        let file = folder.appendingPathComponent("answer")
        guard let self, let which = try? String(contentsOf: file, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: file)
        guard let sheet = self.window.attachedSheet else { return }
        let first = which.trimmingCharacters(in: .whitespacesAndNewlines) == "first"
        self.window.endSheet(sheet, returnCode: first ? .alertFirstButtonReturn : .alertSecondButtonReturn)
      }
    }
  #endif

  /// The question shown now, for a check of it.
  private var shownQuestion: NSAlert?

  /// The window's questions that a quit settles: the check at launch's answered Not Now as the quit is asked, the quit
  /// question answered Quit once no program is left.
  let quitQuestions = QuitQuestions()

  /// What to ask before quitting while programs use the tinySA through the app: nil when none does.
  private func quitQuestion() -> NSAlert? {
    #if STORE_EDITION
      return nil
    #else
      let using = automation?.sessions.all ?? []
      guard !using.isEmpty else { return nil }
      let alert = NSAlert()
      let names = using.map(\.name)
      let first = using[0]
      alert.messageText =
        names.count == 1
        ? "\(first.name) is using the tinySA" + (first.purpose.map { " (\($0))" } ?? "")
        : "\(names.dropLast().joined(separator: ", ")) and \(names.last!) are using the tinySA"
      alert.informativeText =
        "Quitting \(Edition.name) ends \(names.count == 1 ? "its session" : "their sessions"). Recordings are saved and "
        + "closing commands run. Anything else \(names.count == 1 ? "it's" : "they're") doing stops. Quit anyway?"
      alert.addButton(withTitle: "Quit")
      alert.addButton(withTitle: "Cancel")
      shownQuestion = alert
      return alert
    #endif
  }

  /// The quit question answered Cancel: what waited for the quit goes on. The check at launch, answered Not Now by the
  /// quit and not by the person, is asked again, the tinySA read afresh (it may have changed meanwhile), its markers
  /// waiting for the answer as they did.
  private func quitCancelled() {
    guard launchCheckHeldForQuit else { return }
    launchCheckHeldForQuit = false
    setupCheckedThisRun = false
    Self.log.notice("the quit cancelled: the check at launch asked again")
    analyzerFound(for: "the check at launch asked again")
  }

  /// A recording in progress is stopped and saved (and the GIF the editor shows saved), GIFs being made are written,
  /// and programs' sessions are closed (their recordings saved, their end commands sent) before the app quits, however
  /// long that takes (`finishThenQuit`). While programs use the tinySA through it, asked first.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    let programs = automation?.sessions.all.count ?? 0
    let sheet = window.attachedSheet == nil ? "no sheet" : "a sheet open"
    Self.log.notice("quit asked: \(programs, privacy: .public) programs' sessions, \(sheet, privacy: .public)")
    if !quitAgreed, let question = quitQuestion(), window.isVisible {
      quitQuestions.showing(question, .quit, on: window)
      question.beginSheetModal(for: window) { [weak self] response in
        guard let self else { return }
        self.quitQuestions.answered(question)
        guard response == .alertFirstButtonReturn else {
          NSApp.reply(toApplicationShouldTerminate: false)
          self.quitCancelled()
          return
        }
        self.quitAgreed = true
        self.finishThenQuit()
      }
      return .terminateLater
    }
    quitAgreed = true
    guard gifs?.isBusy == true || automation?.busyAtQuit == true else { return .terminateNow }
    finishThenQuit()
    return .terminateLater
  }

  /// Quit Now was chosen while the quit waited for recordings: what wasn't saved is lost.
  private let quitNowChosen = Flag()

  /// The window's recording saved (and GIFs being made written), and programs' sessions closed (their recordings
  /// saved, their end commands sent), then the quitting goes on. However long that takes: a busy Mac and a long
  /// recording make it slow, and up to 1.7 a quit after 15 s lost the GIF. Past half a second the window says so, with
  /// Quit Now.
  private func finishThenQuit() {
    let recording = gifs?.isBusy == true
    let programs = automation?.busyAtQuit == true
    guard recording || programs else {
      NSApp.reply(toApplicationShouldTerminate: true)
      return
    }
    let began = Date()
    var left = 2
    var wait: QuitWait?
    var answered = false
    let answer = { [weak self] in
      guard !answered else { return }
      answered = true
      wait?.close()
      let chosen = self?.quitNowChosen.isSet == true ? "Quit Now chosen" : "everything saved"
      Self.log.notice(
        "the quit went on after \(Date().timeIntervalSince(began), format: .fixed(precision: 1), privacy: .public) s: \(chosen, privacy: .public)"
      )
      NSApp.reply(toApplicationShouldTerminate: true)
    }
    let done = {
      left -= 1
      if left == 0 { answer() }
    }
    if let gifs, recording { gifs.finish(then: done) } else { done() }
    if let automation, programs {
      let stop = quitNowChosen
      Thread {
        automation.endSessions(until: { stop.isSet })
        automation.finishRecordings(until: { stop.isSet })
        DispatchQueue.main.async { MainActor.assumeIsolated { done() } }
      }.start()
    } else {
      done()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
      MainActor.assumeIsolated {
        guard let self, !answered else { return }
        let shown = QuitWait()
        wait = shown
        Self.log.notice("the quit waits for recordings to be saved: the window says so")
        shown.show(on: self.window, recording: recording, programs: programs) { [weak self] in
          self?.quitNowChosen.set()
          answer()
        }
      }
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    Self.log.notice("quitting")
    // Quit while widened for a recording: the window goes back to its width first, so AppKit's own saved frame and
    // its place keep that width, not the wide one, as the narrowing back would have.
    if widenedFrom != nil, window.isVisible, !Self.neverShown, !window.styleMask.contains(.fullScreen) {
      let frame = Self.frameToKeep(now: window.frame, widenedFrom: widenedFrom, widenedTo: widenedTo)
      toolbarSetWidth = frame.width
      window.setFrame(frame, display: false)
      WindowPlace.save(window, frame: frame)
    }
    #if !STORE_EDITION
      control?.stop()
    #endif
    // Programs' sessions and recordings were waited for as the quit was asked (`finishThenQuit`). Quit Now chosen
    // there, or a session stuck: the end commands of those still listed sent at once, so the analyzer is put back as
    // each program asked, and the files of GIFs still being written removed, nothing left behind.
    quitNowChosen.set()
    automation?.sendEndCommandsLeft()
    let removed = GIFLeftovers.removeAll()
    if removed > 0 { Self.log.notice("quitting: \(removed, privacy: .public) files of GIFs not saved removed") }
    // Long enough for the session to let go as it should: AUTO back on, Trace 2's points put back, the markers
    // following the peaks themselves again, each command answered.
    session.stop(timeout: 6)
    ProcessInfo.processInfo.endActivity(activity)
    if restarting { Self.startAgain() }
  }

  // MARK: Restarting for the other look

  /// The quit under way is a restart (`restart`).
  private var restarting = false

  /// Settings › Appearance › Liquid Glass changed. The look is the program's from its start (`LookChoice`), so a
  /// restart is offered each time the setting isn't the running look's. Changed back before a restart, nothing is
  /// asked.
  @objc func lookChanged(_ sender: Any?) {
    guard LookChoice.restartChangesLook else { return }
    let alert = NSAlert()
    alert.messageText =
      "Liquid Glass turns \(Preferences.liquidGlass ? "on" : "off") when \(Edition.name) restarts"
    alert.informativeText = Self.restartNote(recording: gifs.isRecording)
    alert.addButton(withTitle: "Restart")
    alert.addButton(withTitle: "Later")
    let settings = SettingsWindow.shared.make()
    guard settings.isVisible else {
      if alert.runModal() == .alertFirstButtonReturn {
        perform(#selector(AppDelegate.restart), with: nil, afterDelay: 0, inModes: [.common])  // as below
      }
      return
    }
    alert.beginSheetModal(for: settings) { [weak self] response in
      guard response == .alertFirstButtonReturn else { return }
      // Once the sheet is gone: a quit settles the sheets still open first. From the run loop, not a block on the main
      // queue: a quit that waits for recordings runs the run loop inside this call, and the main queue, still in the
      // block, ran nothing more. The saves never ended, "Saving…" stayed and the recordings were lost (1.8.0 to 1.9.0).
      self?.perform(#selector(AppDelegate.restart), with: nil, afterDelay: 0, inModes: [.common])
    }
  }

  /// What the restart's question adds: what a restart does to a recording under way, or nothing.
  static func restartNote(recording: Bool) -> String {
    recording ? "A recording is in progress. Restarting stops it and saves it." : ""
  }

  /// The app quits as from its menu, with every question a quit asks, and starts again. Never called in a block on the
  /// main queue (`lookChanged`).
  @objc func restart() {
    restarting = true
    NSApp.terminate(nil)
    restarting = false  // still here: the quit was called off
  }

  /// The app started again once this process has gone: as the last thing a quit does.
  private static func startAgain() {
    let app = Bundle.main.bundleURL
    guard app.pathExtension == "app" else { return }
    let again = Process()
    again.executableURL = URL(fileURLWithPath: "/bin/sh")
    again.arguments = [
      "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open -n \"$2\"", "sh",
      "\(getpid())", app.path,
    ]
    do { try again.run() } catch { log.error("couldn't start again: \(error.localizedDescription, privacy: .public)") }
  }

  // MARK: SessionDelegate

  func session(_ session: Session, show image: CGImage) {
    let sizeChanged = self.image.map { $0.width != image.width || $0.height != image.height } ?? true
    self.image = image
    if connectRule.picture() { sayNote() }
    if replay == nil { view.show(image) }  // a replay shows its own; the latest live picture as it ends
    if markerRowsWanted { ringRows() }  // the markers' rings follow their markers as the picture changes
    if sizeChanged { updateWindowShape() }
  }

  /// The analyzer's picture's size, in its pixels.
  private var pictureSize: CGSize {
    image.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 480, height: 320)
  }

  /// The width the list takes beside the screen: none while it's hidden.
  private var listSpace: CGFloat { listShown ? screenAndList.listWidth : 0 }

  /// The width that isn't the picture's: the room at its sides (`PictureSides`), and the list while it's shown.
  private var besidePicture: CGFloat { listSpace + view.sides.width }

  /// The window's smallest: at least 480 points for the picture and the room at its sides, and as tall as a picture
  /// that wide would be (whatever size a feeding program's pictures are), the list beside it while it's shown. Above
  /// that, any size (`windowWillResize`).
  private func updateWindowShape() {
    let picture = pictureSize
    // Never narrower than the title bar's buttons fit at their narrowest (`toolbarNarrowest`): once they've given all
    // the room they can, the window goes no smaller. Today that's under 480 points.
    let width = max(480, toolbarNarrowest - listSpace)
    // The content runs under the title bar, so its smallest counts the bar.
    window.contentMinSize = NSSize(
      width: width + listSpace, height: width * picture.height / picture.width + window.barOverContent)
    window.contentResizeIncrements = NSSize(width: 1, height: 1)
    // A shown window narrower than that, as a frame restored from the other look can be (480 points, where Liquid
    // Glass needs 711), goes out to it at once, rather than through a widening whose room stays as its narrowest.
    let least = window.frameRect(forContentRect: NSRect(origin: .zero, size: window.contentMinSize)).width
    if window.isVisible, !Self.neverShown, !window.styleMask.contains(.fullScreen),
      let frame = Self.outToNarrowest(window.frame, least: least, visible: window.screen?.visibleFrame)
    {
      Self.log.notice("window: out to its narrowest, \(Int(frame.width)) points, from \(Int(self.window.frame.width))")
      toolbarSetWidth = frame.width
      window.setFrame(frame, display: true, animate: false)
    }
  }

  /// The narrowest the title bar's items fit, beside the window's buttons: every button its picture alone, the gaps
  /// narrow and the outlines snug (`ToolbarFit`'s last step). Worked out as the toolbar is fitted.
  private var toolbarNarrowest: CGFloat = 0

  /// Dragging an edge or a corner resizes the window as any Mac window: exactly what's dragged changes. The picture
  /// fits inside at the largest size that keeps its shape, centred (`ScreenView.pictureRect`), and the bands either
  /// side move the window. Up to 1.7 the window kept the picture's shape as it was dragged, so a window docked full
  /// height left its place as its edge was dragged. Zoom, the View menu's sizes and the list set their frames
  /// themselves.
  func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
    Self.resized(frameSize)
  }

  /// A frame size dragged to, as it stands.
  static func resized(_ proposed: NSSize) -> NSSize { proposed }

  /// The largest window of the picture's shape (what's `beside` it and the title bar aside) that fits in `visible`.
  static func exactFit(in visible: NSSize, chrome: NSSize, beside: CGFloat, picture: CGSize) -> NSSize {
    let room = NSSize(width: chrome.width + beside, height: chrome.height)
    let fit = min(
      (visible.width - room.width) / max(picture.width, 1), (visible.height - room.height) / max(picture.height, 1))
    return NSSize(width: (picture.width * fit + room.width).rounded(.down), height: (picture.height * fit + room.height).rounded(.down))
  }

  /// A double-click on the title bar (or Window › Zoom): the largest window of the picture's shape the screen has room
  /// for, the list beside it while it's shown, its top left kept where it can be; again, the window back as it was.
  func windowWillUseStandardFrame(_ sender: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
    guard sender === window, let visible = sender.screen?.visibleFrame else { return newFrame }
    let size = Self.exactFit(in: visible.size, chrome: sender.chrome, beside: besidePicture, picture: pictureSize)
    var frame = NSRect(x: sender.frame.minX, y: sender.frame.maxY - size.height, width: size.width, height: size.height)
    frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
    frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
    return frame
  }

  /// Back from the Dock: the title bar fitted again (a recording's time or the Last recording link may have come
  /// meanwhile).
  func windowDidDeminiaturize(_ notification: Notification) {
    fitToolbarSoon()
  }

  /// The list beside the screen, or not, as Finder's and Xcode's sidebars: the window's frame stays as it is, and the
  /// picture gives up the list's width or takes it back, fitting what's left (bands beside it as needed). The same as
  /// its text size widens or narrows it. Only a window too narrow for the list and the picture's smallest grows
  /// (`frameForList`). Up to build 510 the window grew and shrank by the list, so a window docked to the screen's right
  /// edge left it.
  private func showList(_ shown: Bool) {
    // Its width follows its text size and its columns' widest values.
    let width = peakList.width
    view.sides = .window(list: shown ? peakList.sideRoom : 0)
    guard shown != listShown || (shown && width != screenAndList.listWidth) else {
      if screenAndList.listWidth != width { screenAndList.listWidth = width }  // hidden, for when it shows
      return
    }
    listShown = shown
    screenAndList.listWidth = width
    if !shown { screenAndList.listShown = false }
    updateWindowShape()
    if !window.styleMask.contains(.fullScreen) {
      let least = window.frameRect(forContentRect: NSRect(origin: .zero, size: window.contentMinSize)).width
      let frame = Self.frameForList(window.frame, least: least, visible: window.screen?.visibleFrame)
      if frame != window.frame { window.setFrame(frame, display: true) }
    }
    // Into a window that has its room by now: the system's inspector, short of room, would grow the window itself,
    // from its left edge whichever edge is docked.
    if shown { screenAndList.listShown = true }
  }

  /// The window's frame as the side list shows, hides or changes width: `frame` as it is, unless it's narrower than
  /// `least` (the list and the picture's smallest). Then it grows to `least`, keeping fixed the edge nearer a screen
  /// edge of `visible` (its right edge for a window docked right, its left otherwise), on the screen.
  static func frameForList(_ frame: NSRect, least: CGFloat, visible: NSRect?) -> NSRect {
    guard frame.width < least else { return frame }
    var grown = frame
    grown.size.width = least
    if let visible {
      let nearerRight = visible.maxX - frame.maxX < frame.minX - visible.minX
      grown.origin.x = nearerRight ? frame.maxX - least : frame.minX
      grown.origin.x = min(max(grown.minX, visible.minX), visible.maxX - min(least, visible.width))
    }
    return grown
  }

  /// `frame` moved left as far as it needs to end at `visible`'s right edge (never past its left one): the list
  /// beside the screen, grown out of the window's right side, not off the screen.
  static func onScreen(_ frame: NSRect, _ visible: NSRect) -> NSRect {
    guard frame.maxX > visible.maxX else { return frame }
    var moved = frame
    moved.origin.x = max(visible.minX, visible.maxX - frame.width)
    return moved
  }

  /// The list as a CSV file, in the order it shows, in the folder GIFs go to.
  private func savePeakList() {
    saveCSV(peakList.csvFile(peakList.rows), label: nil)
  }

  /// The side list's Save Rows as CSV: those rows, named for how many ("(3 rows)").
  private func savePeakRows(_ rows: [PeakLog.Entry]) {
    saveCSV(peakList.csvFile(rows), label: PeakList.rowsLabel(rows.count))
  }

  /// A CSV file of the list's in the folder GIFs go to, said over the picture.
  private func saveCSV(_ csv: String, label: String?) {
    do {
      let saved = try Preferences.saveFolder.save(for: Date(), extension: "csv", label: label) { url in
        try Data(csv.utf8).write(to: url)
      }
      if let moved = saved.moved { Preferences.saveFolder = moved }
      view.flash(saved.note())
    } catch {
      view.flash("Couldn't save the peak list. \(error.localizedDescription)")
    }
  }

  /// The session's note over the picture, or the scene for no tinySA in their place (`ConnectSceneRule`): now, and again
  /// as it's due.
  private func sayNote() {
    let now = Date()
    view.say(status.note, shown: connectRule.shown(at: now))
    connectDue?.invalidate()
    connectDue = connectRule.next(after: now).map { due in
      let timer = Timer(timeInterval: due.timeIntervalSince(now) + 0.01, repeats: false) { [weak self] _ in
        MainActor.assumeIsolated { self?.sayNote() }
      }
      RunLoop.main.add(timer, forMode: .common)
      return timer
    }
  }
  private var connectRule = ConnectSceneRule()
  private var connectDue: Timer?

  func session(_ session: Session, status: Status) {
    gifs.pictureComing = status.why == nil
    // When the picture stopped coming, for GIFs: they end there rather than show it as live.
    if let note = status.note {
      typing.drop()  // a value typed for a keypad can't go now
      gifs.notLive = (note, gifs.notLive?.since ?? Date())
    } else {
      gifs.notLive = nil
    }
    // A feeder's pictures starting, or one that follows the window's choice saying "on" again (it starts over after
    // lending the analyzer, its markers on until it reads the choice): its markers may still show until it has read
    // the window's choice (`FeedMarkers`, written as the window opened), so they're taken for its own for a few
    // seconds, not for ones turned on there.
    if MarkersWait.graceBegins(
      wasFed: self.status.feeder != nil, said: self.status.feederMarkers, fed: status.feeder != nil,
      says: status.feederMarkers)
    {
      markersGoneBy = max(markersGoneBy, Date().addingTimeInterval(10))  // a following feeder's "on" waited out by this
      // Its "on" while the window wants the markers off: waited for until it says "off", through a borrow of the
      // analyzer too (the status is the analyzer's own then, over USB, the feeder's word not known).
      if status.feederMarkers == "on", !Preferences.analyzerMarkers {
        markersOffUntil = max(markersOffUntil ?? .distantPast, markersGoneBy.addingTimeInterval(MarkersWait.longest))
      } else if let until = markersOffUntil {
        markersOffUntil = max(until, markersGoneBy.addingTimeInterval(MarkersWait.longest))
      }
    }
    if status.feeder != nil, status.feederMarkers == "off" { markersOffUntil = nil }  // the feeder says they're off
    self.status = status
    // An "off" the app couldn't send (another program had the analyzer as the app's peaks were chosen), not while the
    // latest picture shows a keypad (the analyzer refuses it then). From a feeder, sent with its next picture (judged
    // with it), only dropped here.
    sendPendingOff(keypad: liveCover.isKeypad, send: status.feeder == nil)
    peaksButton.isEnabled = status.instrument != .nanoVNA
    clearPeaksButton.isEnabled = peaksButton.isEnabled
    if status.instrument == .nanoVNA { view.showPeaks(nil) }
    gifs.source = status.source
    bands.status = status
    let wasAvailable = traces.available
    traces.status = status
    AnalyzerInput.shared.available = traces.available  // Settings' input pad can be set
    deviceChanged(status)
    if traces.available, !wasAvailable {
      analyzerFound()
      restoreAfterSpurCheck()
    } else if !traces.available, wasAvailable {
      setupKeeper.forget()
      AnalyzerInput.shared.externalGain = nil
      panelWatch.reset()  // the next analyzer's panel read afresh
      measureWatch.reset()
      setupReads.forget()
    }
    // After the found set-up has begun (or been put off), so the gate doesn't open between the two.
    gate { $0.analyzerReady = traces.available }
    connectRule.said(status.note, at: Date())
    sayNote()
    view.controllable = status.controllable && Preferences.controlEnabled
    view.tapEcho = status.feeder != nil
    followHeldMarkers()  // placed by the app over USB, by the tinySA with a feeder's pictures
  }

  /// A click on the picture that can't tap the analyzer: why, for a moment, when the window's note doesn't say it
  /// already (Send Clicks to the tinySA is off, or a feeder that doesn't pass taps on has the analyzer).
  private func untappable() {
    let why = ClickGate.untappable(
      clicksOn: Preferences.controlEnabled, controllable: status.controllable, noteShown: status.note != nil,
      feeder: status.feeder, shortcut: Shortcut.sendClicks.text)
    if let why { view.flash(why) }
  }

  /// Clicks kept from the tinySA's touch calibration screen.
  private var clicks = ClickGate()

  /// The window's subtitle: the tagline, or who records the screen from outside while they do.
  private func updateSubtitle() {
    subtitleText = TitleBar.subtitle(
      recordingFor: otherRecordings, using: automation?.sessions.all ?? [],
      keptByPerson: automation?.sessions.keptByPerson ?? false, waiting: automation?.sessions.waiting ?? [])
  }

  /// The window's title and subtitle in full: "tinySA Screen v1.8.0" over the tagline, or over who records the screen
  /// or uses the tinySA (`updateSubtitle`).
  var titleText = TitleBar.title(Bundle.main.infoDictionary) {
    didSet { showTitle() }
  }
  private var subtitleText = TitleBar.tagline {
    didSet { showTitle() }
  }

  /// The title and subtitle as the title bar has room for them (`ToolbarFit.title`), in the toolbar's title item
  /// (`WindowTitleView`): in full, short (the name over the version, which takes the tagline's place:
  /// `TitleBar.compact`), or not at all. The window's own title, which it keeps for the Window menu, Mission Control
  /// and VoiceOver, is hidden.
  private func showTitle() {
    if window.title != titleText { window.title = titleText }
    if window.subtitle != subtitleText { window.subtitle = subtitleText }
    if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
    titleView.words = (titleText, subtitleText)
    titleView.form = toolbarFit.title == .short ? .short : .full
    let shown = toolbarFit.title != .none
    if toolbarShowing.contains(.windowTitle) != shown { showInToolbar(.windowTitle, shown, refit: false) }
  }

  /// The window's title in its toolbar.
  private lazy var titleView = WindowTitleView()

  // MARK: Reference level hold

  /// Whether the app manages the reference level: Peaks › tinySA Markers, with the Ref level hold on to raise it for
  /// their readouts.
  nonisolated private static var managesReference: Bool { Preferences.analyzerMarkers && (Preferences.refLevelHoldSeconds ?? 0) > 0 }

  /// After a set-up (the tinySA found, Reset, the check's Set Up): a level set by hand that it found, while the app
  /// manages the reference level, is the hold's to keep for the markers or end, as a level it held before is.
  private func adoptReference() {
    guard Self.managesReference, setupKeeper.state.panel?.manualReference == true, referenceHold.held == nil else { return }
    referenceHold.adopt()
  }

  /// The reference level hold: fed every frame, its commands sent as the app's own (the set-up follows them), the level
  /// it keeps saved for the next launch, and AUTO put back on as the app lets go of the analyzer (quitting, lending it).
  private func startReferenceHold() {
    let hold = referenceHold
    let session = session
    let keeper: SetupKeeper = setupKeeper
    let automation: Automation? = automation
    hold.holdSeconds = { Preferences.refLevelHoldSeconds }
    hold.recording = { session.recorder.recordingCount > 0 }
    // A tinySA on USB with its picture coming; a program's session that set the reference level itself has it.
    // Not before the set-up made as the tinySA was found, and the check at launch, are done (`StartGate`).
    let setUpFirst = startGate
    hold.mayAct = {
      let status = session.status
      return status.instrument == .tinySA && status.controllable && status.feeder == nil && status.note == nil
        && !setUpFirst.waiting
    }
    hold.taken = { automation?.referenceTaken == true }
    // No raise for the tinySA's markers' readouts under a program at work: it would cut its sweep and change the scale.
    hold.programsAtWork = { !(automation?.sessions.all.isEmpty ?? true) }
    hold.send = { commands, done in
      session.send(commands) { result in
        var took = false
        if case .success(let replies) = result {
          took = replies.count == commands.count
            && zip(commands, replies).allSatisfy { AnalyzerConsole.refusal($1, to: $0) == nil }
        }
        if took { DispatchQueue.main.async { keeper.followed(commands, ours: true) } }
        done(took)
      }
    }
    hold.onChange = { level in
      Self.remember(level, Preferences.Key.referenceHeld)
      keeper.referenceHeld(level != nil)
    }
    // With tinySA Markers and the hold on, the reference level is the app's: the check at launch doesn't ask about it,
    // Reset leaves it, and a level set by hand that either finds is the hold's (`adoptReference`).
    keeper.managesReference = { Self.managesReference }
    // With Peaks › tinySA Markers, their points are kept under their readouts at the top of the tinySA's graph, from
    // the tinySA's own list of them (`marker`: its shell thread, so it goes between drawings, the live screen kept on
    // and no sweep cut, as the set-up's reads do).
    hold.markersChosen = { Preferences.analyzerMarkers }
    // The levels shown aren't the input's while MEASURE runs or Trace 1 shows SUBTRACT (its panel's "Norm."): the
    // hold stands aside then. NORMALIZE shows nothing of itself; its levels, tens of dB over the input, are past the
    // hold's cap (`ReferenceHold.inputLimit`).
    hold.levelsRelative = {
      let panel = keeper.state.panel
      if let measurement = panel?.measurement { return "MEASURE \(measurement) is on" }
      return panel?.subtract == true ? "Trace 1 shows SUBTRACT" : nil
    }
    // The tinySA's External gain, as the set-up reads it: the cap on believed levels moves with it (−20 dB, +40 dBm).
    hold.externalGain = { keeper.state.externalGain }
    hold.ask = { [weak self] command in
      let asked = Date()
      guard case .success(let run) = session.console([command], timeout: 5, reads: true), run.stopped == nil else {
        return nil
      }
      let reply = run.sent.first?.reply
      // The same list tells a press on the graph where the markers are (`KnownMarkers`), with no question of its own.
      if command == "marker", let reply { DispatchQueue.main.async { self?.markersListed(reply, asked: asked) } }
      return reply
    }
    // The markers the app placed follow the peaks themselves again, and AUTO comes back on.
    let markers = heldMarkers
    let checking = spurGate
    let attenuation = attenuationHold
    let activeMarker = keeper.activeMarker
    let quitting = quitNowChosen
    session.beforeLetGo = { [weak self] send in
      // The attenuation check's attenuation put back as it was, then AUTO for the attenuation hold's. The check is over
      // then: nothing of it may follow to an analyzer a feeder or a program has taken.
      let restoring = checking.take()
      var restored = true
      for command in restoring where !send(command) { restored = false }
      if !restoring.isEmpty {
        DispatchQueue.main.async { self?.spurCheckLetGo(restoring, restored: restored) }
      }
      attenuation.lettingGo(send)
      markers.lettingGo(send)
      hold.lettingGo(send)
      // Last, as it's the least of them: only as the app quits, not to hold up a program that waits for the tinySA.
      guard quitting.isSet else { return }
      if let off = markers.offOnItsWay {
        activeMarker.lastOff()
        if off.allSatisfy(send) { Preferences.markersHeldOn = nil }
      }
      activeMarker.lettingGo(send)
    }
    // The app works on Trace 2 and the markers only while it has the tinySA to itself: over USB, no feeder, no
    // program's session (a read or a write with a drawing would cost a program reading every sweep that sweep).
    markers.mayAct = {
      let status = session.status
      return status.instrument == .tinySA && status.tunable && status.controllable && status.feeder == nil
        && status.note == nil && (automation?.sessions.all.isEmpty ?? true)
    }
    markers.waits = { setUpFirst.waiting }
    // One list of the tinySA's markers for both: the hold's (every 2 s while it lists them) tells the app's markers
    // of one moved at the tinySA too.
    hold.onList = { reply, asked in markers.listed(reply, asked: asked) }
    // A marker dragged on the picture (the tinySA moved it): left where it was put at once, before any list shows it.
    onMarkerDragged = { [weak self] n in self?.heldMarkers.pin(n, why: "dragged in the window") }
    markers.maySend = { automation?.sessions.holder == nil }
    markers.placed = { [weak self] in self?.markersSettled() }
    markers.listedAfterPlacing = { [weak self] reply, asked in
      guard let self else { return }
      self.markersListed(reply, asked: asked)
      if self.peakList.source == .markers, self.listShown || Preferences.peakSounds { self.updateMarkerRows() }
    }
    // Trace 2 found in another mode under the markers (a program's set-up put Max Decay back on it, say): in Max Hold
    // again, as Clear Peaks puts it, every trace starting over.
    markers.notMaxHold = { [weak self] in
      Self.log.notice("tinySA Markers: Trace 2 wasn't in Max Hold, so it's put back in Max Hold")
      self?.startMarkersHoldOver()
    }
    // One left held as the app last quit without letting go: kept on while the tinySA still shows it.
    if let level = Preferences.referenceHeld {
      hold.resume(level)
      keeper.referenceHeld(true)
    }
    _ = session.onFrame { snapshot, time in hold.seen(snapshot, at: time) }
    let unitKnown = unitWatch
    automation?.levelUnit = { unitKnown.unit }
    automation?.referenceHold = {
      hold.held.map { (level: $0, autoAt: hold.autoAt(holdFor: Preferences.refLevelHoldSeconds)) }
    }
  }

  /// A hold's level kept for the next launch (the reference level's, the attenuation's), written at once on whatever
  /// thread the hold stepped on. The settings handler hops to the main thread itself (`preferencesChanged`), and these
  /// keys aren't settings (`SettingsSeen.memory`). Written later on the main thread, the level the hold let go as the
  /// app quit stayed (the main thread is busy stopping the session until it exits), and the next launch took it up
  /// again, a level set by hand taken for the hold's.
  nonisolated static func remember(_ level: Double?, _ key: String, defaults: UserDefaults = Preferences.defaults) {
    if let level { defaults.set(level, forKey: key) } else { defaults.removeObject(forKey: key) }
  }

  /// Settings › Device: the analyzer as the session has it, from what it said when found. Nothing is asked for this.
  private func deviceChanged(_ status: Status) {
    let device = AnalyzerInput.shared
    let analyzer = status.feeder == nil && status.note == nil ? session.analyzer : nil
    let connection = AnalyzerInput.connectionText(port: analyzer?.port, feeder: status.note == nil ? status.feeder : nil)
    if device.connection != connection { device.connection = connection }
    if device.model != analyzer?.model { device.model = analyzer?.model }
    if device.firmware != analyzer?.firmware { device.firmware = analyzer?.firmware }
    if connection == AnalyzerInput.notConnected {
      device.rbw = nil
      device.sweepTime = nil
      device.attenuation = nil
    }
  }

  // MARK: The tinySA's input

  /// The input read off every frame of a tinySA (not a NanoVNA's), each sweep's warnings worked out on the main thread.
  private func startInputWatch() {
    let watch = inputWatch
    let session = session
    watch.minimumHeight = { Preferences.peakRule().minimumHeight }
    // Levels go to dBm by the tinySA's level unit; with none known, or V or W, the warnings stay off.
    let units = unitWatch
    watch.unit = { units.unit }
    // The External gain as the set-up reads it (`ext_gain`, or the panel's "Gain:" from a feeder's pictures), the
    // watch's own reading of the panel while it isn't known.
    watch.externalGain = setupKeeper
    _ = session.onFrame { snapshot, time in
      guard session.status.instrument == .tinySA else { return }
      watch.seen(snapshot, at: time)
    }
    watch.onSweep { [weak self] sweep in
      DispatchQueue.main.async { self?.inputSwept(sweep) }
    }
    let report = inputReport
    automation?.inputWarnings = { report.now }
    // The attenuation hold, on the same sweeps, its commands the app's own (the set-up follows them).
    let hold = attenuationHold
    let keeper: SetupKeeper = setupKeeper
    let automation: Automation? = automation
    let setUpFirst = startGate
    let checking = spurGate
    hold.holdSeconds = { Preferences.attenuationHoldSeconds }
    hold.recording = { session.recorder.recordingCount > 0 }
    hold.mayAct = {
      let status = session.status
      return status.instrument == .tinySA && status.controllable && status.feeder == nil && status.note == nil
        && !setUpFirst.waiting
    }
    hold.taken = { automation?.attenuationTaken == true }
    hold.waiting = { checking.running }
    hold.send = { commands in
      session.send(commands) { result in
        guard case .success(let replies) = result, replies.count == commands.count,
          zip(commands, replies).allSatisfy({ AnalyzerConsole.refusal($1, to: $0) == nil })
        else { return }
        DispatchQueue.main.async { keeper.followed(commands, ours: true) }
        // The tinySA's own word on the level, read back between drawings (no sweep cut): the hold goes by it when the
        // panel's picture is slow to say it, or misread.
        let auto = commands.last == AttenuationHold.Action.auto.commands[0]
        session.between(["attenuate"]) { result in
          guard case .success(let replies) = result, let level = replies.first.flatMap(AttenuationHold.readBack) else {
            return
          }
          watch.confirmed(attenuation: level, auto: auto)
        }
      }
    }
    // A read that differs from the level held, settled by the tinySA's own word: its value, AUTO as last read.
    hold.askBack = {
      session.between(["attenuate"]) { result in
        guard case .success(let replies) = result, let level = replies.first.flatMap(AttenuationHold.readBack) else {
          return
        }
        watch.confirmed(attenuation: level, auto: nil)
      }
    }
    // Its attenuation by hand counts as AUTO for Attenuation: Auto: the check at launch doesn't list it, and Reset
    // leaves it.
    hold.onChange = { level in
      Self.remember(level, Preferences.Key.attenuationHeld)
      keeper.attenuationHeld(level != nil)
    }
    if let level = Preferences.attenuationHeld {
      hold.resume(level)
      keeper.attenuationHeld(true)
    }
    watch.onSweep { sweep in hold.seen(sweep) }
    automation?.attenuationHold = { hold.held }
  }

  /// A sweep's warnings: the side list's level column, programs' report, and the message over the input's limit once
  /// an episode.
  private func inputSwept(_ sweep: InputWatch.Sweep) {
    // Settings › Device's attenuation, as the panel last said it.
    let attenuation = inputWatch.setting
    if AnalyzerInput.shared.attenuation != attenuation { AnalyzerInput.shared.attenuation = attenuation }
    if spurCheck.running {
      spurStep(sweep)
      return
    }
    // The check's findings are for the span it ran on.
    if let span = spurSpan, span != sweep.start...sweep.stop {
      spurSpan = nil
      // Its findings stay with the rows that were there for it (`SpurCheck.Findings`).
      peakList.spurFindings.leave(at: Date())
      inputFlags.clearRows()
    }
    let misread = inputFlags.implausible
    let message = inputFlags.sweep(sweep, rows: peakList.log.entries, near: sweep.near)
    if let level = inputFlags.implausible, misread == nil {
      Self.log.notice(
        "Input warnings skipped: \(InputLimits.text(level), privacy: .public) dBm at the input is more than a tinySA's input survives (\(InputLimits.text(InputLimits.implausible), privacy: .public) dBm), so it's taken for a misread of the levels or their unit")
    }
    if peakList.inputWarnings != inputFlags.rows { peakList.inputWarnings = inputFlags.rows }
    peakList.inputEstimated = inputFlags.estimated
    peakList.inputGainUnknown = inputFlags.gainUnknown
    let entries = peakList.log.entries
    let near = Int64((Double(sweep.near) * sweep.perColumn).rounded())
    inputReport.set(
      worst: inputFlags.worst,
      signals: inputFlags.rows.compactMap { id, warning in
        entries.first { $0.id == id }.map { (frequency: $0.frequency, near: near, warning: warning) }
      })
    if let message { showOverLimit(message) }
  }

  /// The message over the input's limit: what happened, what to do, and a button that sets enough attenuation (20 dB,
  /// more for a stronger signal) where the app may set the tinySA. Said in the window instead while another sheet
  /// shows.
  private func showOverLimit(_ message: OverLimit.Message) {
    Self.log.notice("\(message.title, privacy: .public)")
    let settable = Self.offersAttenuation(
      settable: status.settable && programLock == nil && status.feeder == nil, lna: message.lna,
      holding: attenuationHold.held != nil)
    guard window.attachedSheet == nil, overLimitAlert == nil else {
      view.flash("\(message.title). \(message.advice)", for: 6)
      return
    }
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = message.title
    alert.informativeText = message.advice
    if settable { alert.addButton(withTitle: message.button) }
    alert.addButton(withTitle: settable ? "Not Now" : "OK")
    overLimitAlert = alert
    quitQuestions.showing(alert, .change("the message over the tinySA's input limit"), on: window)
    alert.beginSheetModal(for: window) { [weak self] response in
      self?.quitQuestions.answered(alert)
      guard let self else { return }
      self.overLimitAlert = nil
      guard settable, response == .alertFirstButtonReturn else { return }
      // Asked again as it's clicked: the hold may have begun while the message showed (it opened at launch, before the
      // hold acted), and set more than the button's. Set by hand under it, the button's level was the user's to the
      // hold, which left it there, lower than its own, after the app quit.
      let holding = self.attenuationHold.held != nil
      guard
        Self.setsOnClick(
          settable: self.status.settable && self.programLock == nil && self.status.feeder == nil, lna: message.lna,
          holding: holding)
      else {
        return self.view.flash(
          holding
            ? "The attenuation was left to the Attenuation hold, which raised it while the message showed."
            : "The attenuation wasn't set, as the app can't set the tinySA now.",
          for: 6)
      }
      self.setAttenuation(message.sets)
    }
  }

  /// Whether a click on the message's attenuation button sets it: asked as it's clicked, as when the message opened
  /// (`offersAttenuation`), so the button never sets less under the attenuation hold that began meanwhile.
  nonisolated static func setsOnClick(settable: Bool, lna: Bool, holding: Bool) -> Bool {
    offersAttenuation(settable: settable, lna: lna, holding: holding)
  }

  /// Whether the message over the input's limit offers its attenuation button: where the app may set the analyzer,
  /// with the LNA off (no attenuator then), and not while the attenuation hold holds. The hold has raised the
  /// attenuation already, to keep the signal 3 dB under near compression, more than the button's: a button that set less
  /// would fight it, the hold would take its level for one set by hand and leave it, and the analyzer would stay set by
  /// hand after the app quits.
  nonisolated static func offersAttenuation(settable: Bool, lna: Bool, holding: Bool) -> Bool {
    settable && !lna && !holding
  }

  /// Sets the tinySA's attenuation by hand to `decibels` (LEVEL › ATTENUATE), as the app's own command: the set-up
  /// follows it.
  private func setAttenuation(_ decibels: Double) {
    let keeper: SetupKeeper = setupKeeper
    let command = "attenuate \(Int(decibels.rounded()))"
    session.send([command]) { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        if case .success(let replies) = result, let reply = replies.first, AnalyzerConsole.refusal(reply, to: command) == nil {
          keeper.followed([command], ours: true)
          Self.log.notice("Attenuation set to \(Int(decibels.rounded()), privacy: .public) dB, from the message over the input limit")
        } else {
          self.view.flash("The tinySA didn't take the attenuation. Set it on the tinySA with LEVEL › ATTENUATE.")
        }
      }
    }
  }

  // MARK: The attenuation check

  /// Peaks › Check for tinySA Spurs: the attenuation raised 10 dB and put back exactly, the side list's rows marked by
  /// what their signals did (`SpurCheck`).
  @objc func checkForSpurs(_ sender: Any?) {
    if let lock = programLock { return view.flash(lock) }
    guard !spurReading else { return }
    spurReading = true
    // The attenuation in use as the tinySA says it, read between drawings: the panel's picture can still show the
    // level before the attenuation hold's latest step, and the check would put that one back.
    session.between(["attenuate"]) { [weak self] result in
      let level: Double?
      if case .success(let replies) = result { level = replies.first.flatMap(AttenuationHold.readBack) } else { level = nil }
      DispatchQueue.main.async { self?.startSpurCheck(readBack: level) }
    }
  }

  /// The tinySA's attenuation read back before the check: asked once at a time.
  private var spurReading = false

  /// The check started from the attenuation the tinySA read back (`checkForSpurs`).
  private func startSpurCheck(readBack: Double?) {
    spurReading = false
    if let lock = programLock { return view.flash(lock) }
    let busy = !(automation?.sessions.all.isEmpty ?? true)
    let setting = SpurCheck.setting(panel: inputWatch.setting, readBack: readBack, held: attenuationHold.held)
    let started = spurCheck.start(
      setting: setting, programAtWork: busy, unit: unitWatch.unit,
      minimumHeight: Preferences.peakRule().minimumHeight, at: Date())
    switch started {
    case .failure(let refusal):
      view.flash(refusal.message, for: 6)
    case .success(let commands):
      if let original = spurCheck.original { spurGate.set(SpurCheck.restoring(original)) }
      spurSwept = Date()
      Self.log.notice("Checking for tinySA spurs: \(commands.joined(separator: ", "), privacy: .public)")
      view.flash("Checking for tinySA spurs…", for: 4)
      sendForCheck(commands)
      watchSpurCheck()
    }
  }

  /// A sweep for the check: its commands sent, and its report into the side list once it's over.
  private func spurStep(_ sweep: InputWatch.Sweep) {
    spurSwept = Date()
    let step = spurCheck.step(sweep)
    sendForCheck(step.commands)
    guard let report = step.report else { return }
    spurGate.set(nil)
    guard report.failure == nil else {
      Self.log.notice("tinySA spurs: \(report.summary, privacy: .public)")
      view.flash(report.summary, for: 6)
      return
    }
    spurSpan = sweep.start...sweep.stop
    peakList.minimumHeight = Preferences.peakRule().minimumHeight
    peakList.spurFindings.add(report.marks, span: sweep.start...sweep.stop)
    // The note says what the list shows: the rows struck through now.
    let summary = report.summary(struck: peakList.struckSignals(peakList.log.entries))
    Self.log.notice("tinySA spurs: \(summary, privacy: .public)")
    if let floors = report.floors {
      Self.log.info(
        "tinySA spurs: the floor \(floors.before, format: .fixed(precision: 1), privacy: .public) dBm before, \(floors.after, format: .fixed(precision: 1), privacy: .public) after"
      )
    }
    for line in report.lines where line.origin != .notChecked {
      let levels = { (l: [Double]) in l.map { String(format: "%.1f", $0) }.joined(separator: " ") }
      Self.log.info(
        "tinySA spurs: \(Double(line.frequency) / 1e6, format: .fixed(precision: 3), privacy: .public) MHz \(line.origin.csv, privacy: .public): before \(levels(line.before), privacy: .public), after \(levels(line.after), privacy: .public)"
      )
    }
    view.flash(summary, for: 6)
    for mark in report.marks where mark.origin == .compressed {
      inputFlags.compressed(at: mark.frequency, near: mark.near, attenuation: mark.attenuation)
    }
  }

  /// The check given up when no sweep comes for a while (a keypad or a screen open on the tinySA): the attenuation
  /// put back.
  private func watchSpurCheck() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
      guard let self, self.spurCheck.running else { return }
      guard Date().timeIntervalSince(self.spurSwept) > 2 * SpurCheck.patience else { return self.watchSpurCheck() }
      self.endSpurCheck(because: "as no sweep came")
    }
  }

  /// The check ended before its time (no sweep came, a program began using the tinySA): the attenuation put back, and
  /// said so only once the tinySA took it. A tinySA that didn't (unplugged, a program holding it) has it put back
  /// once it's connected and free again (`restoreAfterSpurCheck`).
  private func endSpurCheck(because why: String) {
    let commands = spurCheck.cancel()
    spurGate.set(nil)
    guard !commands.isEmpty else { return }
    let keeper: SetupKeeper = setupKeeper
    let source = status.source
    session.send(commands) { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        if case .success(let replies) = result, replies.count == commands.count,
          zip(commands, replies).allSatisfy({ AnalyzerConsole.refusal($1, to: $0) == nil })
        {
          keeper.followed(commands, ours: true)
          self.view.flash("The attenuation check stopped, \(why). The attenuation is put back as it was.", for: 6)
        } else {
          self.spurRestorePending = (commands, source)
          Self.log.notice(
            "The attenuation check's \(commands.joined(separator: ", "), privacy: .public) wasn't taken: sent once the tinySA is connected and free again")
          self.view.flash(
            "The attenuation check stopped, \(why), and the tinySA didn't take its attenuation back. It's put back "
              + "once the tinySA is connected again.", for: 6)
        }
      }
    }
  }

  /// The analyzer let go during the check (a feeder or a program took it, the app quitting): its attenuation already
  /// sent back (`beforeLetGo`), the check over, so its watch sends nothing more.
  private func spurCheckLetGo(_ commands: [String], restored: Bool) {
    if !restored { spurRestorePending = (commands, status.source) }
    guard spurCheck.running else { return }
    _ = spurCheck.cancel()
    spurGate.set(nil)
    view.flash(
      restored
        ? "The attenuation check stopped, as the tinySA was let go. The attenuation is put back as it was."
        : "The attenuation check stopped, as the tinySA was let go. Its attenuation is put back once it's connected "
          + "again.", for: 6)
  }

  /// The attenuation a check that ended early couldn't put back, with the analyzer it's for.
  private var spurRestorePending: (commands: [String], source: String)?

  /// That attenuation put back, once the same tinySA is connected over USB and no program holds it.
  private func restoreAfterSpurCheck() {
    guard let pending = spurRestorePending, traces.available, programLock == nil, status.feeder == nil,
      status.source == pending.source
    else { return }
    spurRestorePending = nil
    Self.log.notice(
      "The attenuation check's attenuation put back now: \(pending.commands.joined(separator: ", "), privacy: .public)")
    sendForCheck(pending.commands)
  }

  /// The check's commands, as the app's own: the set-up follows them.
  private func sendForCheck(_ commands: [String]) {
    guard !commands.isEmpty else { return }
    let keeper: SetupKeeper = setupKeeper
    session.send(commands) { result in
      DispatchQueue.main.async {
        guard case .success = result else {
          Self.log.notice("The attenuation check's \(commands.joined(separator: ", "), privacy: .public) wasn't confirmed")
          return
        }
        keeper.followed(commands, ours: true)
      }
    }
  }

  // MARK: Other programs

  /// Answers the command line and other programs on the control socket; the window says what they record.
  private func startControl(listening: Bool = true) {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "(built from source)"
    automation = Automation(
      session: session, isApp: true, version: version,
      build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
    automation.announce = { [weak self] note in
      DispatchQueue.main.async { self?.view.flash(note) }
    }
    // Programs' peaks as the window holds them (Settings › Peaks), and the window's own hold for screenshots.
    Preferences.configure(automation)
    let windowHold = peakHold
    automation.windowPeaks = { Preferences.peakHold ? windowHold.state : nil }
    automation.windowPeaksPaused = { Preferences.peakHold && windowHold.paused }
    // The tinySA's RBW, sweep time and External gain for status, as the set-up knows them: nothing asked for it.
    if let keeper = setupKeeper {
      automation.readings = {
        let state = keeper.state
        return (state.rbw, state.sweepTime, state.externalGain)
      }
    }
    automation.onRecordingsChange = { [weak self] names in
      DispatchQueue.main.async {
        self?.otherRecordings = names
        self?.updateSubtitle()
      }
    }
    // Programs' sessions: named in the subtitle; a hold locks what would reach the analyzer.
    automation.sessions.onChange = { [weak self] in
      // At once from the window's own menus (Keep, Take Back); from a program's thread, on the main one soon.
      if Thread.isMainThread {
        MainActor.assumeIsolated { self?.sessionsChanged() }
      } else {
        DispatchQueue.main.async { self?.sessionsChanged() }
      }
    }
    // The window's own keeper of the analyzer's set-up, which programs' work sets up too; and what they put right
    // said in the window.
    automation.setup = setupKeeper
    automation.onSetUp = { [weak self] outcome in
      DispatchQueue.main.async { self?.setUpDone(outcome, by: .program) }
    }
    #if !STORE_EDITION
      // A program closing the window a program opened (`--show`): never one the person opened or has turned to since,
      // and not while a recording, the editor or another program's session would be cut short.
      automation.onClose = { [weak self] in
        DispatchQueue.main.sync {
          guard let self else { return ControlReply(ok: true) }
          var reply = ControlReply(ok: true)
          reply.closed = false
          if !Self.openedInBackground {
            reply.note = "\(Edition.name)'s window stays open because the person opened it."
            return reply
          }
          if self.personTurnedToWindow {
            reply.note = "\(Edition.name)'s window stays open because the person is using it."
            return reply
          }
          if self.gifs.isBusy {
            return .failure(
              "\(Edition.name)'s window stays open. Closing it would cut short a recording or a GIF open in the editor.",
              code: .busy)
          }
          let others = self.automation.sessions.all.map(\.name) + self.automation.recordingsNow
          if !others.isEmpty {
            return .failure(
              "\(Edition.name)'s window stays open. Still using it: \(others.joined(separator: ", ")).", code: .busy)
          }
          reply.closed = true
          self.quitAgreed = true  // the program asked: nothing to ask the person
          // A moment first, for this reply (and a session's last line) to reach the program. From the run loop, not a
          // block on the main queue, which a quit's wait would hold (`lookChanged`).
          NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0.3, inModes: [.common])
          return reply
        }
      }
    #endif
    #if !STORE_EDITION
      if listening { startListening() }
    #endif
  }

  #if !STORE_EDITION
    /// The control socket opened, programs' way to the app: once everything `automation` asks the window for is set
    /// (`startReferenceHold`, `startInputWatch`), so no program's request reads one of those as the main thread writes it.
    private func startListening() {
      let automation = automation!
      let server = ControlServer { request, connection in automation.handle(request, on: connection) }
      do {
        try server.start()
        control = server
      } catch {
        // Another copy of the app answers already, or the socket can't be made: the window works without it.
        FileHandle.standardError.write(Data("\(Edition.name): no control socket (\(error))\n".utf8))
      }
    }
  #endif

  #if DEBUG && !STORE_EDITION
    /// A program holding the analyzer, pictured without the analyzer, the control socket or the person's focus (as the
    /// other demos): the subtitle naming it, a click and Escape locked, Custom Span's Set locked, the View menu's items,
    /// Keep the tinySA to Myself with a program waiting, Take Back's two steps, and the end. Each step's state printed.
    private func programDemo(screen: URL) {
      guard let folder = ProcessInfo.processInfo.environment["TINYSA_SCREEN_EDITOR_SNAPSHOTS"],
        let source = CGImageSourceCreateWithURL(screen as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
      else { exit(1) }
      let out = URL(fileURLWithPath: folder)
      try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
      startControl(listening: false)
      session(session, show: image)
      window.setSizeBelowBar(NSSize(width: 960 + besidePicture, height: 640))
      func say(_ text: String) { print("CHECK \(text)") }
      func save(_ name: String) {
        // The window, and any other of the app's showing (a sheet, the span picker), each a picture of its own.
        let others = NSApp.windows.filter { $0 !== self.window && $0.isVisible && $0.frame.width > 50 }
        for (i, shown) in ([self.window] + others).enumerated() {
          // Drawn from the window's own views (macOS 27 gives the window server's pictures blank): AppKit's drawing,
          // without the title bar, and without SwiftUI's text.
          guard let content = shown.contentView,
            let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)
          else { continue }
          content.cacheDisplay(in: content.bounds, to: bitmap)
          let url = out.appendingPathComponent(i == 0 ? "\(name).png" : "\(name)-\(i).png")
          try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }
        say("\(name): subtitle \"\(window.subtitle)\"")
      }
      /// The words of the sheet over the window (an alert): its texts and buttons.
      func sheetWords() -> String {
        guard let sheet = window.attachedSheet, let content = sheet.contentView else { return "no sheet" }
        var words: [String] = []
        func look(_ view: NSView) {
          if let button = view as? NSButton, !button.title.isEmpty {
            words.append("[\(button.title)]")
          } else if let field = view as? NSTextField, !field.stringValue.isEmpty {
            words.append(field.stringValue)
          }
          view.subviews.forEach(look)
        }
        look(content)
        return words.joined(separator: " | ")
      }
      func menuItem(_ action: Selector) -> String {
        let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
        let enabled = validateMenuItem(item)
        return "\(item.title.isEmpty ? NSStringFromSelector(action) : item.title) enabled \(enabled) state \(item.state.rawValue)"
      }
      var id = ""
      let steps: [(TimeInterval, () -> Void)] = [
        (1.0, { save("program-none") }),
        (0.1, {
          // From another thread, as the control socket's sessions come.
          let automation = self.automation!
          let opened = DispatchSemaphore(value: 0)
          var made = ""
          DispatchQueue.global().async {
            made = automation.openLocalSession(name: "record.py", pid: 4242, purpose: "step 3 of 9", hold: true)
            opened.signal()
          }
          opened.wait()
          id = made
        }),
        (0.5, { save("program-holds") }),
        (0.1, {
          say("lock: \(self.programLock ?? "none")")
          say("menu: \(menuItem(#selector(self.takeBack(_:)))); \(menuItem(#selector(self.toggleKeep(_:))))")
          self.view.onTap?(200, 120, false)
        }),
        (0.3, { save("program-click-locked") }),
        (0.1, { self.escape(nil) }),
        (0.3, { save("program-escape-locked") }),
        (0.1, { self.bands.chooseSpan(nil) }),
        (2.5, { save("program-span-picker") }),
        (0.1, {
          for other in NSApp.windows where other !== self.window && other.isVisible { other.close() }
          self.toggleKeep(nil)
          // A program's change waiting meanwhile, named in the subtitle.
          let automation = self.automation!
          DispatchQueue.global().async {
            var request = ControlRequest(command: "picture", sweeps: 1)
            request.name = "logger.py"
            request.wait = 2
            let reply = automation.handle(request)
            DispatchQueue.main.async { say("logger.py's wait while kept: \(reply.code ?? "ok")") }
          }
        }),
        (0.8, { save("program-kept-waiting") }),
        (2.0, {
          say("menu while kept: \(menuItem(#selector(self.toggleKeep(_:))))")
          self.toggleKeep(nil)
        }),
        (0.3, { save("program-kept-off") }),
        (0.1, { self.takeBack(nil) }),
        (0.8, {
          save("program-take-back-ask")
          say("sheet: \(sheetWords())")
        }),
        (0.1, {
          if let sheet = self.window.attachedSheet { self.window.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
        }),
        (0.3, {
          say("events after asking: \(self.automation.events(for: id).map { "\($0.event ?? "") by \($0.by ?? "-")" })")
          say("menu just after asking: \(menuItem(#selector(self.takeBack(_:))))")
          self.takeBack(nil)  // within the minute: a note, no sheet
        }),
        (0.3, {
          save("program-take-back-again")
          self.automation.sessions.backdateWanted(by: 61)
          say("menu a minute after asking: \(menuItem(#selector(self.takeBack(_:))))")
          self.takeBack(nil)
        }),
        (0.8, {
          save("program-end-hold-ask")
          say("sheet: \(sheetWords())")
        }),
        (0.1, {
          if let sheet = self.window.attachedSheet { self.window.endSheet(sheet, returnCode: .alertFirstButtonReturn) }
        }),
        (0.4, {
          say("events after ending: \(self.automation.events(for: id).map { "\($0.event ?? "") \($0.note ?? "")" })")
          say("lock after ending: \(self.programLock ?? "none")")
          save("program-hold-ended")
          self.automation.closeLocalSession(id)
        }),
        (0.4, { save("program-gone") }),
        (0.2, { exit(0) }),
      ]
      var delay: TimeInterval = 0
      for (wait, step) in steps {
        delay += wait
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { step() }
      }
    }
  #endif

  // MARK: Settings

  /// Settings changed (here or in the Settings window): the seconds kept are what they say, clicks tap or don't.
  private var themeColorBefore: ThemeColor?

  @objc private func preferencesChanged() {
    // Posted on whichever thread wrote the setting. Off the main thread, what follows (the side list's published state,
    // SwiftUI's update waiting on the main thread) deadlocked against the main thread's own update of the list, and the
    // window froze (1.8.0, the attenuation hold's first step up, from the frames queue).
    guard Thread.isMainThread else {
      DispatchQueue.main.async { [weak self] in self?.preferencesChanged() }
      return
    }
    // Not for AppKit's own keys: it saves the window's frame at every step of a drag by the title bar.
    guard settingsSeen.changed(Preferences.defaults.dictionaryRepresentation()) else { return }
    recordShown = nil  // Record's tooltip names the save folder and the longest recording: set again at the next tick
    // The theme colour chosen: what's drawn in it is drawn again, once the peaks below have their colour.
    let themeColor = Preferences.themeColor
    let themeColorChanged = themeColorBefore != nil && themeColorBefore != themeColor
    themeColorBefore = themeColor
    defer { if themeColorChanged { ThemeColor.changed() } }
    // Settings › Peaks › Line at peak minimum: the held line drawn again as it now has it.
    if PeakHold.flatLine != Preferences.lineAtPeakMinimum {
      PeakHold.flatLine = Preferences.lineAtPeakMinimum
      peakHold.flatLineChanged()
    }
    // Settings › Peaks › Allow label overflow: the picture where it goes now, its labels laid out again.
    let room = Preferences.allowLabelOverflow && !PeakOverlay.roomRefused
    if PeakOverlay.roomAbove != room {
      PeakOverlay.roomAbove = room
      view.labelRoomTurned()
    }
    let clicksOn = Preferences.controlEnabled
    view.controllable = status.controllable && clicksOn
    // Send Clicks to the tinySA turned on or off (its menu item, its shortcut, Settings): said over the picture, where
    // nothing else shows it.
    if let before = clicksOnBefore, before != clicksOn {
      view.flash(ClickGate.turned(on: clicksOn, shortcut: Shortcut.sendClicks.text))
    }
    clicksOnBefore = clicksOn
    if !clicksOn, typing.holdsValue { typing.drop() }  // a value typed for a keypad can't go now
    view.inkSeconds = TimeInterval(Preferences.inkSeconds)
    updatePeakSoundsButton()
    updatePeakHold()
    followMarkersSettings()
    // The Max Decay button's choice ends once what the rule goes by changes: the Peaks choice, or Peak hold time
    // crossing 1 minute while peaks are kept. The rule applies again.
    if let choice = Preferences.decayChoice(), choice.basis != decayBasis {
      Self.log.notice(
        "Max Decay \(choice.hidden ? "hidden" : "shown", privacy: .public) with its button: the choice ends, as the Peaks choice or Peak hold time changed")
      Preferences.setDecayChoice(nil)
    }
    // Peaks' choice or Peak hold time changed: Max Decay hidden or shown, once the settings written together have all
    // changed (tinySA Markers turns Peak hold off, then the markers on). At launch, only noted.
    if decayRule.acted == nil {
      _ = decayRule.look(hidden: decayHidden, markers: Preferences.analyzerMarkers)
    } else if !decayRuleDue {
      decayRuleDue = true
      DispatchQueue.main.async { [weak self] in
        self?.decayRuleDue = false
        self?.followDecayRule()
      }
    }
    traces.updateDecay()  // the tinySA's markers chosen or let go: Max Decay's trace is another
    // For a feeder that follows it: the analyzer's markers only when they're chosen, so they never show with the
    // app's peaks (written when it changes).
    tellFeeder(markers: Preferences.analyzerMarkers)
    let kept = Preferences.keptSeconds
    guard kept != keptSeconds else { return }
    keptSeconds = kept
    session.recorder.keepRecent = TimeInterval(kept)
    updateGIFControls()
    updateReplayButton()
  }

  /// Send Clicks to the tinySA as the settings last said, to tell when it's turned on or off.
  private var clicksOnBefore: Bool?
  /// The settings as the handler last saw them.
  private var settingsSeen = SettingsSeen()

  @objc func showSettings(_ sender: Any?) {
    SettingsWindow.shared.show()
  }

  // MARK: Dragging on the picture

  /// Where a press picked up one of the tinySA's markers (`routePress`), until its touch goes down there; then whether
  /// the touch down is that marker's drag, to name once it's let go; and whether a touch is down.
  private var markerPress: (x: Int, y: Int)?
  private var markerDragging = false
  private var touchIsDown = false

  /// A release that didn't go to the tinySA (refused, dropped, or a program holding it): the touch is over all the same,
  /// so the next one going down is told apart again, and no marker's drag is named for it.
  private func touchEnded() {
    touchIsDown = false
    markerDragging = false
  }
  /// Where the tinySA's markers are, as last listed by anyone (`markersListed`), for a press on the graph.
  private var knownMarkers = KnownMarkers()

  /// A list of the tinySA's markers (`marker`'s reply), asked for at `asked` over `span` (the set-up's, unless the read
  /// says), whoever asked: what a press on the graph goes by while it's fresh (`KnownMarkers`).
  private func markersListed(_ reply: String, asked: Date, span: SweepRange?? = nil) {
    guard let listed = DragPickup.Listed.from(reply) else { return }
    knownMarkers.listed(.init(markers: listed, at: asked, span: span ?? setupKeeper.state.span))
    listedMarkers.listed(reply, asked: asked)
  }

  /// The tinySA's markers as its own list last gave them, with their levels, for the side list (`ListedMarkers`).
  private var listedMarkers = ListedMarkers()
  /// When the side list last asked for the list itself, while its answer is still to come.
  private var markersListAsked: Date?

  /// The side list's tinySA Markers rows, a row a signal a marker lands on (`PeakLog.update(markers:)`), from the
  /// markers on the tinySA, as its own list gives them, whoever turned them on (the app placing them, the person, a
  /// program, a reset, a measurement), each at the level the tinySA shows for it. A marker's time is the app's for a
  /// marker it placed, else when the list first showed it. Where no list is fresh (a
  /// program at work, the tinySA through a feeder), the markers the app placed, at their levels as it worked them out.
  /// In a unit other than decibels, only those. A marker whose frequency is outside the span isn't listed. Nor are the
  /// markers just turned on, until the app has placed them (`HeldMarkers.placesSoon`): the rows stay as they are.
  private func updateMarkerRows() {
    let now = Date()
    listMarkersIfDue(now)
    if heldMarkers.placesSoon, peakList.markerLog.entries.contains(where: \.held) { return }
    let placed = heldMarkers.readings
    let span = setupKeeper.state.span
    let step =
      placed?.step ?? span.map { Double($0.stop - $0.start) / Double(max(($0.points ?? 450) - 1, 1)) } ?? 1
    let near = Int64(max(step, 1) * 3)
    let unit = unitWatch.unit
    let listed =
      unit?.isDecibels == false || heldMarkers.placesSoon || !heldMarkers.listsPlaced(listedMarkers.at)
      ? nil
      : listedMarkers.readings(
        at: now, placed: placed?.markers, near: near, within: span.map { ($0.start, $0.stop) }, step: step)
    let changes = peakList.updateMarkers(listed ?? placed?.markers, step: step, unit: unit?.name ?? LevelUnit.dBm.name)
    soundMarkers(changes)
  }

  /// The peak sounds for the tinySA's markers, as their rows changed: an enter sound as a marker lands on a row, and one
  /// leave sound for the rows every marker left together, as for labels (`PeakSounds.markers`). Live only.
  private func soundMarkers(_ changes: PeakLog.MarkerChanges) {
    guard replay == nil, !changes.landed.isEmpty || !changes.left.isEmpty else { return }
    let sounds = PeakSounds.shared
    sounds.markerHolds = { [weak self] row, enter in
      guard let self, let i = self.peakList.markerLog.place(ofID: row) else { return !enter }
      return self.peakList.markerLog.entries[i].held == enter
    }
    sounds.markers(landed: changes.landed.map(\.id), left: changes.left.map(\.id))
  }

  /// The tinySA asked for its markers (`marker`: its shell thread, no sweep cut) for the side list, every 2 seconds at
  /// most while no other list came, one at a time, as the app's own markers are listed: over USB, with no program at
  /// work and the set-up made as the tinySA was found done first.
  private func listMarkersIfDue(_ now: Date) {
    guard listedMarkers.at.map({ now.timeIntervalSince($0) >= ReferenceHold.listEvery }) ?? true,
      markersListAsked.map({ now.timeIntervalSince($0) >= ListedMarkers.fresh }) ?? true
    else { return }
    let markers = heldMarkers
    guard markers.mayAct(), markers.maySend(), !markers.waits() else { return }
    markersListAsked = now
    let session = session
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let asked = Date()
      var reply: String?
      if case .success(let run) = session.console(["marker"], timeout: 5, reads: true, borrows: false),
        run.stopped == nil
      {
        reply = run.sent.first?.reply
      }
      if let reply { markers.listed(reply, asked: asked) }  // the app's markers read it too, for one moved at the tinySA
      DispatchQueue.main.async {
        guard let self else { return }
        self.markersListAsked = nil
        if let reply { self.markersListed(reply, asked: asked) }
      }
    }
  }

  /// Where a press on the picture goes (`ScreenView.routePress`). On the tinySA's graph, read from the latest picture
  /// (`DragPickup`): a marker or the trigger line under it is the tinySA's at once, as before, and anywhere else on that
  /// screen (the grid, the panel, the readouts at the top, the frequencies and the waterfall) it waits to be a click or
  /// a drag. Markers the picture can't show (on a hidden trace, a symbol under another's: more on, by what's known of
  /// the set-up, than symbols seen, or not known) are taken from what's known of them without asking (`KnownMarkers`:
  /// the latest list of them, whoever asked, and the app's own placement), while that's fresher than 3 seconds. Else
  /// the tinySA is asked (`marker`, which runs in its shell thread and cuts no sweep), and a press beyond every marker
  /// point last known moves the window at once if dragged meanwhile. Menus, keypads and the tinySA's other screens are
  /// the tinySA's at once. For the click that brings the window forward (`activating`), which only a drag acts on, what
  /// the tinySA picks up counts over USB with nothing else holding it; with a feeder's pictures or a program holding
  /// the tinySA, its drag moves the window.
  /// The picture now, and what a press on it picks up (a marker, the trigger line) or waits for: worked out once a
  /// picture, as the pointer asks it as it moves (`clickLabels`) and a press does (`routePress`).
  private func pickupNow() -> (Snapshot, DragPickup)? {
    guard let image else { return nil }
    let multiBand = setupKeeper.state.panel?.multiBand == true
    if let kept = pickupKept, kept.image === image, kept.multiBand == multiBand { return kept.found }
    let found = Snapshot(image).flatMap { screen in
      DragPickup(screen: screen, multiBand: multiBand).map { (screen, $0) }
    }
    pickupKept = (image, multiBand, found)
    return found
  }
  private var pickupKept: (image: CGImage, multiBand: Bool, found: (Snapshot, DragPickup)?)?

  /// Whether a click at the screen's pixel `x`, `y` adds or takes away a custom label (`command`: a ⌘-click), changing
  /// nothing: what the pointer shows, by the same gates and the same decision as the click (`labelByHand`,
  /// `plainClickLabels`, `PeakHold.wouldLabel`). A plain click labels only where its press would wait to be a click,
  /// not where the tinySA takes it at once (a marker or the trigger line it picks up).
  func clickLabels(_ x: Int, _ y: Int, command: Bool) -> Bool {
    guard customLabelsShown, liveCover == .graph else { return false }
    if command { return peakHold.wouldLabel(at: x, y, plain: false) }
    guard
      Self.plainClicksLabel(
        peaksShown: customLabelsShown, needCommand: Preferences.customLabelsNeedCommand, onGraph: liveCover == .graph),
      status.instrument != .nanoVNA, let (_, pickup) = pickupNow(), pickup.pickup(x: x, y: y) == nil,
      pickup.waits(x: x, y: y)
    else { return false }
    return peakHold.wouldLabel(at: x, y, plain: true)
  }

  private func routePress(_ x: Int, _ y: Int, activating: Bool) -> ScreenView.PressRoute {
    markerPress = nil
    // The click that brings the window forward drags on the tinySA only where it's the window's own: over USB with
    // nothing else holding it. Else its drag moves the window.
    let tinySAs = !activating || (traces.available && programLock == nil)
    guard replay == nil, liveCover == .graph, status.instrument != .nanoVNA, let (screen, pickup) = pickupNow()
    else { return tinySAs ? .now : .waits }
    if let picked = pickup.pickup(x: x, y: y) {
      guard tinySAs else { return .waits }
      Self.clickLog.notice("press at \(x, privacy: .public) \(y, privacy: .public): picks up the \(picked == .marker ? "marker" : "trigger line", privacy: .public)")
      if picked == .marker { markerPress = (x, y) }
      return .picksUp
    }
    guard pickup.waits(x: x, y: y) else { return tinySAs ? .now : .waits }
    // Over USB, with the tinySA's own list to ask for, unless a program holds it (its clicks are refused anyway); the
    // panel picks nothing up.
    guard traces.available, programLock == nil, pickup.columns.contains(x) else { return .waits }
    if let on = setupKeeper.state.markers?.count, on <= pickup.markers.count { return .waits }
    let span = setupKeeper.state.span
    let points = span?.points
    let placed = heldMarkers.placedMarkers
    let under = { (listed: [DragPickup.Listed]) in
      DragPickup(screen: screen, listed: listed, points: points)?.pickup(x: x, y: y) == .marker
    }
    // Known without asking: a list or a placement fresher than 3 seconds.
    if let known = knownMarkers.at(Date(), span: span, placed: placed) {
      let marker = under(known)
      Self.clickLog.notice(
        "press at \(x, privacy: .public) \(y, privacy: .public): markers known, \(KnownMarkers.count(known), privacy: .public) on, \(marker ? "one under it" : "none under it", privacy: .public)")
      guard marker else { return .waits }
      markerPress = (x, y)
      return .picksUp
    }
    // Else asked. Beyond every marker point last known, its drag is the window's meanwhile.
    let beyond = knownMarkers.lastKnown(span: span, placed: placed).map { !under($0) } ?? false
    let lately = knownMarkers.list.map { list in
      "listed \(Int(Date().timeIntervalSince(list.at))) s ago\(KnownMarkers.same(list.span, span) ? "" : " over another span")"
    }
    Self.clickLog.notice(
      "press at \(x, privacy: .public) \(y, privacy: .public): markers \(lately ?? "never listed", privacy: .public)\(beyond ? ", beyond every one last known" : "", privacy: .public)")
    let session = session
    let asked = Date()
    let press = view.pressNumber
    DispatchQueue.global(qos: .userInteractive).async { [weak self] in
      var reply: String?
      if case .success(let run) = session.console(["marker"], timeout: 2, reads: true), run.stopped == nil {
        reply = run.sent.first?.reply
      }
      DispatchQueue.main.async {
        guard let self else { return }
        let took = Int(Date().timeIntervalSince(asked) * 1000)
        if let reply { self.markersListed(reply, asked: asked) }
        // Not known (no answer, not the list): the tinySA's, as a marker might be there.
        let listed = reply.flatMap(DragPickup.Listed.from)
        let marker = listed.map(under) ?? true
        Self.clickLog.notice(
          "markers asked for a press in \(took, privacy: .public) ms: \(listed.map { "\($0.count) on" } ?? "no list", privacy: .public), \(marker ? "one under it" : "none under it", privacy: .public)")
        // The press let go meanwhile (its tap sent), or another one routed since: nothing for this answer to do.
        guard self.view.awaitsAnswer(press) else {
          return Self.clickLog.notice("the markers' answer came for an earlier press: dropped")
        }
        if marker { self.markerPress = (x, y) }
        self.view.pressAnswered(marker: marker, press: press)
      }
    }
    return beyond ? .waitsAsking : .asks
  }

  /// A press that picked up a marker let go at the screen's column `x`: which marker it was, from the tinySA's list
  /// (the firmware moves the marker it picked up to the point under the touch), to `markerDragged`.
  private func markerLetGo(at x: Int) {
    guard traces.available, let image, let screen = Snapshot(image) else { return }
    let session = session
    let points = setupKeeper.state.span?.points
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let asked = Date()
      guard case .success(let run) = session.console(["marker"], timeout: 5, reads: true), run.stopped == nil,
        let reply = run.sent.first?.reply, let listed = DragPickup.Listed.from(reply)
      else { return }
      let n = DragPickup(screen: screen, listed: listed, points: points)?.dragged(to: x)
      DispatchQueue.main.async {
        self?.markersListed(reply, asked: asked)
        if let n { self?.markerDragged(n) }
      }
    }
  }

  /// Told the number of a marker the person dragged on the picture (or picked up with a click), once it's let go:
  /// the tinySA turned its tracking off and it stays where they put it.
  var onMarkerDragged: ((Int) -> Void)?

  private func markerDragged(_ n: Int) {
    Self.clickLog.notice("marker \(n, privacy: .public) dragged on the picture")
    onMarkerDragged?(n)
  }

  private static let clickLog = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "clicks")

  /// A ⌘-click on the picture: a label added by hand to the held line's peak there (`PeakHold.label(at:_:)`), with
  /// Peaks › Labels or Box. Anything else plays the error sound and does nothing: no peak there, one under the held
  /// line as it's drawn (not a peak by the rule, and the line covers it), one labelled already, Peaks › None or
  /// tinySA Markers, a replay showing.
  private func labelByHand(_ x: Int, _ y: Int) {
    let pick: PeakHold.HandPick = customLabelsShown ? peakHold.label(at: x, y) : .none
    Self.clickLog.notice("⌘-click at \(x, privacy: .public) \(y, privacy: .public): \(String(describing: pick), privacy: .public)")
    if !labelPicked(pick) { NSSound.beep() }
  }

  /// The app's own peaks shown, as Peaks › Labels or Box, on the tinySA's live picture: custom labels can be
  /// added there.
  private var customLabelsShown: Bool {
    replay == nil && Preferences.peakHold && !Preferences.analyzerMarkers && status.instrument != .nanoVNA
  }

  /// A plain click on the picture at the screen's pixel `x`, `y`, before it's the tinySA's tap: a custom label added
  /// to the peak there (by the stricter `PeakHold.plainPick`) or one there taken away, and true; else false, and it's
  /// tapped. Never while Settings › Custom labels need ⌘-click is on, nor off the tinySA's graph.
  private func plainClickLabels(_ x: Int, _ y: Int) -> Bool {
    guard
      Self.plainClicksLabel(
        peaksShown: customLabelsShown, needCommand: Preferences.customLabelsNeedCommand, onGraph: liveCover == .graph)
    else { return false }
    let pick = peakHold.label(at: x, y, plain: true)
    Self.clickLog.notice("click at \(x, privacy: .public) \(y, privacy: .public): \(String(describing: pick), privacy: .public)")
    return labelPicked(pick)
  }

  /// Whether a plain click may add or take away a custom label: the app's peaks shown, Settings › Custom labels need
  /// ⌘-click off, and the tinySA's graph on its screen (not a menu, a form or a keypad).
  static func plainClicksLabel(peaksShown: Bool, needCommand: Bool, onGraph: Bool) -> Bool {
    peaksShown && !needCommand && onGraph
  }

  /// What a click's label did, followed: true when it added or took one away.
  private func labelPicked(_ pick: PeakHold.HandPick) -> Bool {
    switch pick {
    case .top:
      PeakSounds.shared.byHand(enter: true)
      return true
    case .removed(let top):
      PeakSounds.shared.byHand(enter: false)
      // Gone for good: from the list, and from GIFs from now on (their own hold keeps the window's labels by hand).
      peakList.dismiss(near: top.column)
      session.recorder.noteDismissed(column: top.column, at: Date())
      return true
    case .none, .labelled, .underLine: return false
    }
  }

  /// Help › Keyboard Shortcuts.
  @objc func showKeyboardShortcuts(_ sender: Any?) {
    ShortcutsWindow.shared.show()
  }

  /// The menu's keys that edit text in a text field: ⌘⌫ deletes back to the line's start, ⌥W types ∑, and the Peaks
  /// menu's ⌥ keys type º, ¬, ∫, ç, µ, π and ß.
  static let keysThatEditText: [Shortcut] = [
    .clearPeaks, .waterfall, .noPeaks, .labelsPeaks, .boxPeaks, .customLabels, .tinySAMarkers, .pausePeaks, .peakSounds,
  ]

  /// One of `keysThatEditText` pressed while a text field is being typed in (a band's name, the editor's folder, Custom
  /// Span's boxes, Settings): given to the field's editor before the menus see it, and true. AppKit asks the menus
  /// first for a key with ⌘, and a menu takes the key of an item it has even while that item can't be used.
  static func giveToText(_ event: NSEvent, in responder: NSResponder?) -> Bool {
    guard let editor = responder as? NSTextView, keysThatEditText.contains(where: { $0.matches(event) }) else {
      return false
    }
    editor.keyDown(with: event)
    return true
  }

  /// The main window's own keys among the menus' single-modifier ones: Clear Peaks, Max Decay and Waterfall act only
  /// while it's the key window, as Replay and Escape do. In another of the app's windows the key is that window's.
  static let mainWindowKeys: [Shortcut] = [
    .clearPeaks, .maxDecay, .waterfall, .largerText, .largerTextEquals, .smallerText,
  ]

  /// One of `mainWindowKeys` pressed in another of the app's windows (`window`; a sheet is one too): that window's, as
  /// if the menus didn't have it, and true. AppKit asks the menus first for a key with ⌘, and a menu takes the key of
  /// an item it has even while that item can't be used. ⌘⌫ is the Delete command there first: Edit Band List removes
  /// the selected bands.
  static func giveToWindow(_ event: NSEvent, in window: NSWindow?, main: NSWindow) -> Bool {
    guard let window, window !== main, mainWindowKeys.contains(where: { $0.matches(event) }) else { return false }
    if Shortcut.clearPeaks.matches(event),
      window.firstResponder?.tryToPerform(#selector(NSText.delete(_:)), with: nil) == true
    {
      return true
    }
    if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
    return true
  }

  /// The key being looked for in the menus now is for text being typed: in a text field of any of the app's windows,
  /// or for the tinySA's number keypad in the window (where ⌘⌫ and ⌥W do nothing). Clear Peaks and Waterfall can't be
  /// used for it then.
  private var keyIsForTyping: Bool {
    Self.keyIsForTyping(
      NSApp.currentEvent, typingIn: NSApp.keyWindow?.firstResponder,
      keypad: NSApp.keyWindow === window && liveCover == .numberKeypad)
  }

  static func keyIsForTyping(_ event: NSEvent?, typingIn responder: NSResponder?, keypad: Bool) -> Bool {
    guard let event, event.type == .keyDown else { return false }
    return responder is NSText || keypad
  }

  // MARK: The toolbar: Record

  private func setUpToolbarButton(_ button: NSButton, _ title: String, symbol: String, action: Selector) {
    button.title = title
    button.image = ToolbarLook.symbol(symbol)
    button.target = self
    button.action = action
    button.bezelStyle = .texturedRounded
    button.imagePosition = .imageLeading
    button.imageHugsTitle = true
    button.font = ToolbarLook.font
    // Its name for VoiceOver, also when the title bar has room for its picture alone, or shortens its words.
    button.setAccessibilityLabel(title)
  }

  // The toolbar's buttons, their order and their groups are `ToolbarPlan`'s, the same in both looks. Here: what each
  // button is (`toolbarEntry`), and how each look draws the plan's items.

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { ToolbarPlan.allowed }

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    ToolbarPlan.items(glass: ToolbarLook.glass, showing: toolbarShowing)
  }

  /// The plan's optional buttons that are in the toolbar now (Clear Peaks, the Last recording link).
  private var toolbarShowing: Set<NSToolbarItem.Identifier> = [.windowTitle]

  /// One of the toolbar's buttons, as either look needs it: its name, the button itself (or a view of its own in the
  /// button's place: the traces' row, the link), its menu item should the toolbar ever move it to a » menu, and how
  /// long it stays if it came to that.
  private struct ToolbarEntry {
    let label: String
    var button: ToolbarButton?
    var view: (() -> NSView)?
    let menuForm: () -> NSMenuItem
    var priority = NSToolbarItem.VisibilityPriority.standard
  }

  /// The items give way in steps as the window narrows (`ToolbarFit`), so none goes to the overflow menu. Should one
  /// all the same, the pointer, pen and peaks go first, Record and its link last; there each is a menu item (Band
  /// with its bands).
  private func toolbarEntry(_ identifier: NSToolbarItem.Identifier) -> ToolbarEntry? {
    func item(_ title: String, _ action: Selector) -> () -> NSMenuItem {
      { NSMenuItem(title: title, action: action, keyEquivalent: "") }
    }
    func menu(_ title: String, _ submenu: @escaping () -> NSMenu) -> () -> NSMenuItem {
      {
        let form = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        form.submenu = submenu()
        return form
      }
    }
    switch identifier {
    case .pointer:
      return ToolbarEntry(
        label: "Pointer", button: pointerButton, menuForm: item("Pointer", #selector(togglePointer(_:))),
        priority: .low)
    case .pen:
      return ToolbarEntry(
        label: "Pen", button: penButton, menuForm: item("Pen", #selector(togglePen(_:))), priority: .low)
    case .reset:
      return ToolbarEntry(
        label: "Reset", button: resetButton, menuForm: item("Reset tinySA Setup", #selector(resetSetup(_:))),
        priority: .low)
    case .maxDecay:
      return ToolbarEntry(
        label: "Max Decay", button: traces.decayButton,
        menuForm: item("Max Decay", #selector(toggleMaxDecay(_:))), priority: .low)
    case .waterfall:
      return ToolbarEntry(
        label: "Waterfall", button: waterfallButton, menuForm: item("Waterfall", #selector(toggleWaterfall(_:))),
        priority: .low)
    case .traces:
      return ToolbarEntry(
        label: "Traces", view: { [traces] in traces!.makeView() },
        menuForm: menu("Traces") { [traces] in traces!.overflowMenu }, priority: .low)
    case .peaks:
      return ToolbarEntry(label: "Peaks", button: peaksButton, menuForm: menu("Peaks") { Self.peaksMenu() })
    case .clearPeaks:
      return ToolbarEntry(
        label: "Clear Peaks", button: clearPeaksButton, menuForm: item("Clear Peaks", #selector(clearPeakHold(_:))))
    case .peakSounds:
      return ToolbarEntry(
        label: "Peak Sounds", button: peakSoundsButton,
        menuForm: item("Peak Sounds", #selector(togglePeakSounds(_:))))
    case .band:
      return ToolbarEntry(label: "Band", button: bandButton, menuForm: menu("Band") { [bands] in bands!.overflowMenu })
    case .replay:
      return ToolbarEntry(label: "Replay", button: replayButton, menuForm: item("Replay", #selector(toggleReplay(_:))))
    case .record:
      return ToolbarEntry(
        label: "Record", button: recordButton, menuForm: item("Record GIF", #selector(toggleRecording(_:))),
        priority: .high)
    case .lastGIF:
      return ToolbarEntry(
        label: "Last recording", button: lastGIFButton,
        menuForm: item("Open Last Recording", #selector(openLastGIF(_:))), priority: .high)
    case .sideList:
      return ToolbarEntry(
        label: "Side List", button: sideListButton, menuForm: item("Side List", #selector(toggleSideList(_:))),
        priority: .high)
    default:
      return nil
    }
  }

  func toolbar(
    _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
    willBeInsertedIntoToolbar flag: Bool
  ) -> NSToolbarItem? {
    let item = NSToolbarItem(itemIdentifier: identifier)
    if ToolbarPlan.isGap(identifier) {
      // Room between the buttons: an item of nothing, as wide as the plan says. The first items to give way when the
      // window is narrow; the » menu leaves them out.
      let nothing = NSView()
      nothing.translatesAutoresizingMaskIntoConstraints = false
      nothing.widthAnchor.constraint(
        equalToConstant: ToolbarPlan.gapWidth(identifier, narrow: toolbarFit >= .narrowGaps)
      ).isActive = true
      item.view = nothing
      item.isBordered = false
      item.visibilityPriority = NSToolbarItem.VisibilityPriority(
        rawValue: NSToolbarItem.VisibilityPriority.low.rawValue - 1)
      return item
    }
    if identifier == .windowTitle {
      // The window's title (`WindowTitleView`): no button, no glass, no menu form. Should the toolbar leave something
      // out after all, the title first.
      item.view = titleView
      item.isBordered = false
      item.label = ""
      item.visibilityPriority = NSToolbarItem.VisibilityPriority(
        rawValue: NSToolbarItem.VisibilityPriority.low.rawValue - 2)
      return item
    }
    guard let entry = toolbarEntry(identifier) else { return nil }
    if ToolbarLook.glass, let platter = ToolbarPlan.platter(named: identifier) {
      // macOS 26's look: a platter of the plan is one item, the system's segmented control with the platter's
      // buttons as its segments, on one glass platter (`GlassSegments`).
      item.label = ToolbarPlan.name(of: platter) { [weak self] in self?.toolbarEntry($0)?.label ?? "" }
      item.view = entry.view?() ?? segments(named: identifier, platter)
      item.visibilityPriority = .high
      return item
    }
    // The app's own look: a button is one item, in a fill of its own (`OutlinedToolbarItem`).
    item.label = entry.label
    item.view = entry.view?() ?? entry.button.map { OutlinedToolbarItem($0) }
    item.menuFormRepresentation = entry.menuForm()
    item.visibilityPriority = entry.priority
    return item
  }

  /// In macOS 26's look, a platter's control: the same one again when the toolbar asks again. An optional button has
  /// no segment while it isn't in the toolbar.
  private func segments(named identifier: NSToolbarItem.Identifier, _ platter: [ToolbarPlan.Member]) -> GlassSegments {
    if let made = glassGroups[identifier] { return made }
    for member in platter where member.optional {
      toolbarEntry(member.id)?.button?.isHidden = !toolbarShowing.contains(member.id)
    }
    let group = GlassSegments(platter.compactMap { toolbarEntry($0.id)?.button })
    glassGroups[identifier] = group
    return group
  }
  private var glassGroups: [NSToolbarItem.Identifier: GlassSegments] = [:]

  /// One of the plan's optional buttons put in the toolbar or taken out. In the app's own look its item goes in or
  /// out with the room before it. In macOS 26's look a button on a platter is a segment, there while its button isn't
  /// hidden, and a plain one is an item.
  private func showInToolbar(_ identifier: NSToolbarItem.Identifier, _ shown: Bool, refit: Bool = true) {
    defer { if refit { fitToolbarSoon() } }
    if shown { toolbarShowing.insert(identifier) } else { toolbarShowing.remove(identifier) }
    guard let toolbar = window.toolbar else { return }
    if ToolbarLook.glass, let button = toolbarEntry(identifier)?.button, button.isHidden == shown
    {
      button.isHidden = !shown
    }
    let wanted = ToolbarPlan.items(glass: ToolbarLook.glass, showing: toolbarShowing)
    for (at, item) in toolbar.items.enumerated().reversed() where !wanted.contains(item.itemIdentifier) {
      toolbar.removeItem(at: at)
    }
    for (at, wantedHere) in wanted.enumerated()
    where !(at < toolbar.items.count && toolbar.items[at].itemIdentifier == wantedHere) {
      toolbar.insertItem(withItemIdentifier: wantedHere, at: at)
    }
  }

  /// The room the toolbar leaves between two items in macOS 26's look (measured on macOS 27).
  static let glassSpacing: CGFloat = 8

  /// The Record button turns into Stop while recording, with the GIF's length so far (from the lead-in before Record),
  /// and into Stop & Save while ⌥ is down.
  private func updateGIFControls() {
    // Four times a second while recording (`GIFController`'s clock): Record set again only when what it shows changed,
    // its time to the second or ⌥. Set every tick, its picture was made anew and its segments synced, its tooltip
    // and VoiceOver's words built, and the window laid out after: 1 to 4% of a core while recording (1.8.0).
    // A setting changed meanwhile sets it all again (`recordShown` let go in `preferencesChanged`).
    let shownNow =
      gifs.isRecording
      ? RecordShown(optionDown: optionDown, time: TimeText.duration(gifs.length.rounded(.down))) : nil
    if let shownNow, recordingShown, shownNow == recordShown { return }
    recordShown = shownNow
    let wide = recordButton.title.count
    // Record turned into Stop, or back: the toolbar fitted once Stop's segment has settled. Its first measure in
    // Liquid Glass was 45 points over what's drawn for 1.4 s, and the toolbar took a narrower step for that time and
    // came back (1.8.0). Stop & Save 1:05, later, takes more room: fitted at once.
    let started = gifs.isRecording != recordingShown
    recordingShown = gifs.isRecording
    if started {
      refitsHeldUntil = Date().addingTimeInterval(Self.stopSettles)
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.stopSettles) { [weak self] in self?.fitToolbar() }
    }
    defer { if !started, recordButton.title.count != wide, Date() >= refitsHeldUntil { fitToolbarSoon() } }
    // In macOS 26's look Stop is on, in its red: the toolbar's one colour.
    if ToolbarLook.glass { recordButton.state = gifs.isRecording ? .on : .off }
    if gifs.isRecording {
      let length = gifs.length.rounded(.down)
      let time = TimeText.duration(length)
      recordButton.title = optionDown ? "Stop & Save \(time)" : "Stop \(time)"
      recordButton.image = ToolbarLook.symbol("stop.fill")
      recordButton.contentTintColor = Look.danger
      recordButton.toolTip = Shortcut.tip(
        [
          (.record, "Stops and opens the editor"),
          (.stopAndSave, "Stops and saves the GIF to \(Preferences.saveFolderName)"),
          (.stopAndCopy, "Stops and copies the GIF"),
        ],
        "Stops recording and opens the editor to trim the GIF. Option-click to save it to "
          + "\(Preferences.saveFolderName) without trimming. Recording stops automatically "
          + "\(TimeText.spoken(gifs.longest)) after you click Record.")
      showRecordAccessibility(recording: true, optionDown: optionDown, length: length)
    } else {
      if widenedFrom != nil { DispatchQueue.main.async { [weak self] in self?.narrowBackAfterWidening() } }
      recordButton.title = "Record"
      recordButton.image = ToolbarLook.symbol("record.circle")
      recordButton.contentTintColor = nil
      let leadIn = gifs.leadIn
      let from =
        leadIn > 0 ? "It starts \(TimeText.spoken(leadIn)) before you click Record" : "It starts when you click Record"
      recordButton.toolTip = Shortcut.tip(
        .record,
        "Records a GIF of the screen. \(from) and runs until you stop it, up to \(TimeText.spoken(gifs.longest)).")
      showRecordAccessibility(recording: false, optionDown: false, length: 0)
    }
  }

  /// What VoiceOver says of Record: its name for the action it takes now ("Stop Recording" while recording), the
  /// recording's length as its value, and its tooltip as its help. In the app's own look the toolbar item's label is
  /// what's read, so it follows too; it kept "Record" while recording (1.8.0). The label's text doesn't show in the
  /// title bar, which has pictures and words of its own, so it changes nothing there.
  private func showRecordAccessibility(recording: Bool, optionDown: Bool, length: TimeInterval) {
    let said = Self.recordAccessibility(recording: recording, optionDown: optionDown, length: length)
    recordButton.setAccessibilityLabel(said.label)
    recordButton.setAccessibilityValue(said.value)
    recordButton.setAccessibilityHelp(recordButton.toolTip)
    if !ToolbarLook.glass, let item = window.toolbar?.items.first(where: { $0.itemIdentifier == .record }),
      item.label != said.label
    {
      item.label = said.label
    }
  }

  /// Record's name for VoiceOver and its value: "Record", or while recording "Stop Recording" ("Stop and Save" with
  /// Option down) with the length so far, spoken ("12 seconds").
  static func recordAccessibility(recording: Bool, optionDown: Bool, length: TimeInterval) -> (
    label: String, value: String?
  ) {
    guard recording else { return ("Record", nil) }
    return (optionDown ? "Stop and Save" : "Stop Recording", TimeText.spoken(length))
  }

  // MARK: Replay

  /// Replay (⌫), or Stop Replay: the seconds kept (Settings › Recording › Instant replay memory) played in the picture's
  /// place at up to 20 times their speed, its title over the middle as it starts, then on through the pictures that
  /// came meanwhile to the live screen. Esc, ⌫ or a click on the picture stops it.
  @objc func toggleReplay(_ sender: Any?) {
    if let replay { return replay.stop() }
    guard session.recorder.keepRecent > 0 else {
      return view.flash("Replay needs Instant replay memory. Turn it on in Settings › Recording.", for: 4)
    }
    typing.drop()  // a value being typed for a keypad isn't drawn over the replay
    let replay = Replay(recorder: session.recorder)
    let seconds = replay.start(
      show: { [weak self] frame, done in
        let cover = ScreenState.of(frame.snapshot)  // off the main thread
        DispatchQueue.main.async {
          self?.showReplayed(frame, cover: cover)
          done()
        }
      },
      ended: { [weak self] caughtUp in
        DispatchQueue.main.async { self?.replayEnded(caughtUp) }
      })
    guard let seconds else {
      return view.flash("Nothing to replay yet. No pictures from the tinySA.", for: 4)
    }
    self.replay = replay
    connectRule.replaying = true
    sayNote()
    replayRun = (Date(), seconds, 0, nil, nil, 0, 0)
    view.showReplayTitle(Replay.title(seconds))
    updateReplayButton()
  }

  /// A replayed picture in the live one's place, what covers its graph, the window's peaks as they were then.
  private func showReplayed(_ frame: Replay.Frame, cover: ScreenState) {
    guard replay != nil else { return }
    PeakSounds.shared.stopWatching()  // the peaks' sounds are the live picture's
    peakList.releaseAll()
    view.fadeWaiting()
    view.lightWaiting()
    replayRun?.shown += 1
    if replayRun?.first == nil { replayRun?.first = frame.time }
    replayRun?.last = frame.time
    replayRun?.behind = frame.behind
    if let began = replayRun?.began, frame.time > began { replayRun?.meanwhile += 1 }  // came while it played
    view.show(frame.image)
    view.cover = cover
    view.peakReadouts = peaksShown.readouts(at: frame.time)
    let speed = frame.speed >= Replay.fastest - 0.5 ? Replay.fastest : max(1, frame.speed)
    // The replay's first picture: none new. A new label's wash as long as in a GIF at the replay's speed.
    view.showPeaks(
      frame.peaks, continuing: replayRun?.shown != 1, speed: speed, at: frame.time, replay: .init(labels: frame.labels))
    view.showReplayBadge("Replay at \(Int(speed.rounded()))× · \(TimeText.duration(frame.behind)) behind")
  }

  /// The replay over: the live screen again (its latest picture, what covers it, the window's peaks as they are now).
  private func replayEnded(_ caughtUp: Bool) {
    guard replay != nil else { return }
    replay = nil
    connectRule.replaying = false
    sayNote()
    if let run = replayRun, let first = run.first, let last = run.last {
      let took = Date().timeIntervalSince(run.began)
      let covered = last.timeIntervalSince(first)
      let line =
        "replay of \(Int(run.seconds.rounded())) s kept: \(run.shown) frames, "
        + String(format: "%.1f s of pictures in %.2f s (%.1f×), ", covered, took, covered / max(took, 0.001))
        + "\(run.meanwhile) of them came while it played, "
        + (caughtUp
          ? String(format: "caught up with the live screen (the last %.1f s behind it)", run.behind)
          : "stopped")
      Self.replayLog.notice("\(line, privacy: .public)")
    }
    replayRun = nil
    view.showReplayBadge(nil)
    if let image { view.show(image) }
    view.cover = liveCover
    view.peakReadouts = Preferences.peakDisplay.window
    view.showPeaks(livePeaks, continuing: false)
    updateReplayButton()
    if let said = ConnectSceneRule.replayOver(caughtUp: caughtUp, note: status.note) { view.flash(said) }
  }

  private func updateReplayButton() {
    let on: NSControl.StateValue = replay == nil ? .off : .on
    if replayButton.state != on { replayButton.state = on }
    let kept = session.recorder.keepRecent
    replayButton.toolTip =
      replay == nil
      ? (kept > 0
        ? Shortcut.tip(
          [(.replay, "Starts or stops the replay"), (.escape, "Stops the replay")],
          "Replays the last \(TimeText.spoken(kept)) at up to 20 times normal speed, then returns to the live screen. "
            + "A click on the picture stops it too. Instant replay memory in Settings › Recording sets how long.")
        : Shortcut.tip(.replay, "Replay needs Instant replay memory. Turn it on in Settings › Recording."))
      : Shortcut.tip(either: [.replay, .escape], "Stops the replay and returns to the live screen.")
  }

  /// Record, or Stop; ⌥-click Stop (or ⌥⌘R) to save the GIF as it is.
  @objc func toggleRecording(_ sender: Any?) {
    gifs.toggleRecording(NSApp.currentEvent?.modifierFlags.contains(.option) == true ? .save : .edit)
  }

  /// File › Stop & Save Recording (⌥⌘R), File › Record GIF's alternate: Record while not recording.
  @objc func stopAndSaveRecording(_ sender: Any?) {
    gifs.toggleRecording(.save)
  }

  /// File › Stop & Copy Recording (⌥⌘C): the GIF made as it is and copied, to paste into a chat or an email.
  /// ⌥⌘C copies the recording: while one is running, Stop & Copy (it stops, and the GIF is copied); else the last
  /// recording, as its picture's Copy Animated GIF does.
  @objc func stopAndCopyRecording(_ sender: Any?) {
    guard gifs.isRecording else { return copyLastGIFAnimated(sender) }
    gifs.stopRecording(.copy)
  }

  /// ⌥ went down or up: Stop says whether it saves.
  private func modifiersChanged(_ flags: NSEvent.ModifierFlags) {
    let down = flags.contains(.option)
    guard down != optionDown else { return }
    optionDown = down
    if gifs.isRecording { updateGIFControls() }
  }

  /// ⌥ isn't seen going up in another app: Stop is as the keys are when the app is in front again.
  @objc private func activeChanged() {
    modifiersChanged(NSApp.isActive ? NSEvent.modifierFlags : [])
    frontChanged()
  }

  /// The window came in front or went behind: the toolbar's words and symbols brighten or dim.
  @objc private func frontChanged() {
    ToolbarLook.redraw(window.toolbar)
  }

  /// A GIF just made: Last recording shows its picture, right of Record, its border glowing for a few seconds to show
  /// where it is (with more GIFs still in the making, once they're written too).
  private func showLastGIF(_ url: URL) {
    Preferences.lastRecording = url
    showLastGIFState(pulsing: lastGIFState.made(url))
  }

  /// The latest GIF of before the app started, while its file is there: its picture as Last recording, and ⌘O
  /// opening it, as before the app quit. Not in the showcase's pictures, which have links of their own or none.
  private func restoreLastRecording() {
    #if DEBUG
      if ProcessInfo.processInfo.environment.keys.contains(where: { $0.hasPrefix("TINYSA_SCREEN_SHOWCASE") }) { return }
    #endif
    guard case .none = lastGIFState.shown, let url = Preferences.lastRecording else { return }
    _ = lastGIFState.made(url)
    showLastGIFState(pulsing: false)  // no glow: it's where it was
  }

  /// A GIF in the making, to save or copy (`what`: "Saving…", "Copying…"), or none any more (nil).
  private func makingChanged(_ what: String?) {
    showLastGIFState(pulsing: lastGIFState.making(what))
  }

  // MARK: Last recording's preview

  /// The preview the pointer brings up under Last recording's picture, in place of a tooltip (`RecordingPreview`).
  let recordingPreview = RecordingPreview()

  private func setUpRecordingPreview() {
    lastGIFButton.pointerOver = { [weak self] over in self?.recordingPreview.pointer(overPicture: over) }
    lastGIFButton.pressBegan = { [weak self] in self?.recordingPreview.pressed() }
    recordingPreview.content = { [weak self] in self?.previewContent() }
    recordingPreview.anchor = { [weak self] in self?.previewAnchor() }
    recordingPreview.open = { [weak self] in self?.openLastGIF(nil) }
    recordingPreview.menu = { [weak self] in self?.lastRecordingMenu() }
  }

  /// What the preview shows: the recording the button stands for, while it's a button.
  func previewContent() -> RecordingPreview.Content? {
    guard case .link(let url) = lastGIFState.shown, lastGIFButton.shows == .picture else { return nil }
    return RecordingPreview.Content(
      url: url, frame: lastGIFButton.picture.map(RecordingPicture.screen(of:)),
      recorded: pictured == url ? picturedRecorded : nil, viewer: LastRecordingOpener.viewer(for: url)?.name)
  }

  /// Where the preview points: the button's item in the app's own look, its segment in macOS 26's.
  private func previewAnchor() -> (view: NSView, rect: NSRect)? {
    if let segments = lastGIFButton.segments {
      guard let rect = segments.rect(of: lastGIFButton) else { return nil }
      return (segments, rect)
    }
    let view = lastGIFButton.superview ?? lastGIFButton
    return view.window == nil ? nil : (view, view.bounds)
  }

  /// The tooltip while the recording is being opened: where, and which.
  static func openingRecordingTip(_ url: URL, viewer: String?) -> String {
    [viewer.map { "Opening in \($0)" } ?? "Opening", url.lastPathComponent, Self.folderText(url)]
      .joined(separator: "\n")
  }

  /// A file's folder as a tooltip says it: its full path, the home folder as ~.
  static func folderText(_ url: URL) -> String {
    (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
  }

  /// Last recording's place as `LastGIFState` has it: nothing, the GIF in the making's words (not a button), or the
  /// recording's picture, dimmed while it's being opened.
  private func showLastGIFState(pulsing: Bool) {
    recordingPreview.close()  // what it showed may have changed
    switch lastGIFState.shown {
    case .none:
      lastGIFButton.stopSpinning()  // its timer kept turning a spinner nobody could see
      showLastGIFItem(false)
    case .busy(let what):
      lastGIFButton.shows = .busy(what)  // the words, or where they don't fit the spinner
      lastGIFButton.toolTip = "Saving the recording. Its picture shows here when it's ready."
      lastGIFButton.setAccessibilityLabel(what)
      showLastGIFItem(true)
    case .link(let url):
      // One picture for a recording, once it's read: until then Saving… stays, or for a recording of before the app
      // started a blank shows, never another recording's picture nor a frame that another takes the place of.
      let ready = showPicture(of: url) { [weak self] in self?.showLastGIFState(pulsing: pulsing) }
      if !ready, case .busy = lastGIFButton.shows {
        showLastGIFItem(true)
        return
      }
      if !ready { lastGIFButton.picture = nil }
      if recordingOpener.opening == url {
        // Being opened: not a button until the app that plays it has it.
        lastGIFButton.shows = .opening
        lastGIFButton.toolTip = Self.openingRecordingTip(url, viewer: LastRecordingOpener.viewer(for: url)?.name)
        lastGIFButton.setAccessibilityLabel("Opening the last recording")
      } else {
        lastGIFButton.shows = .picture
        // No tooltip: the pointer brings up its preview. VoiceOver's help has the preview's words.
        lastGIFButton.toolTip = nil
        lastGIFButton.setAccessibilityHelp(
          RecordingPreview.help(url, viewer: LastRecordingOpener.viewer(for: url)?.name))
        lastGIFButton.setAccessibilityLabel("Open the last recording")
      }
      showLastGIFItem(true)
      // Once the toolbar has put the button in its place, and on the recording's own picture.
      if pulsing, ready { DispatchQueue.main.async { [weak self] in self?.lastGIFButton.drawAttention() } }
    }
  }

  /// Last recording's picture, read once for each recording (`LastRecordingReader`).
  private lazy var pictureReader: LastRecordingReader = {
    let reader = LastRecordingReader()
    reader.got = { [weak self] url, read in
      guard let self else { return }
      self.picturedRecorded = read?.recorded
      if let read { self.lastGIFButton.show(read) } else { self.lastGIFButton.picture = nil }
      Self.log.info(
        "Last recording's picture: frame \(read.map { "\($0.index + 1)" } ?? "none", privacy: .public) of \(url.lastPathComponent, privacy: .public)")
    }
    return reader
  }()
  /// The recording whose picture the button has.
  private var pictured: URL? { pictureReader.shown?.url }

  /// Whether the button has `url`'s picture. If not, it's read off the main thread, and `then` is called once the
  /// button has it.
  private func showPicture(of url: URL, then: @escaping () -> Void) -> Bool {
    let stamp = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    #if DEBUG
      // The showcase makes no GIF file: the screen as it is stands for the recording there.
      if Showcase.windowAsked, !FileManager.default.fileExists(atPath: url.path) {
        if pictured != url {
          pictureReader.shown(url, stamp: stamp)
          lastGIFButton.picture = image
          picturedRecorded = (Date().addingTimeInterval(-24), Date())
        }
        return true
      }
    #endif
    return pictureReader.ready(url, stamp: stamp, sizes: RecordingThumbnail.sizes, then: then)
  }
  /// When that recording began and ended, as its file says (`GIFComment`).
  private var picturedRecorded: (start: Date, end: Date)?

  /// How far the title bar's buttons give way to fit the window, each step only when the one before isn't enough, and
  /// back as room comes: never into a » menu.
  enum ToolbarFit: Int, CaseIterable, Comparable {
    /// Every button with its words; Trace 1 to 4 each its own.
    case full
    /// Clear Peaks says Clear.
    case shortClear
    /// Max Decay says Decay.
    case shortDecay
    /// The Trace buttons say T1 to T4.
    case shortTraces
    /// The window's title short: "tinySA Screen" over its version, which takes the tagline's place
    /// (`TitleBar.compact`). What other programs do with the tinySA stays the subtitle. Before the traces join: each
    /// trace in sight matters more than the title's tagline.
    case shortTitle
    /// One Traces button for the four.
    case tracesTogether
    /// Last recording's picture no longer three times as wide as tall: the last thing given up before a button
    /// loses its words.
    case narrowLink
    /// From here buttons show their pictures alone, in `Worded`'s order (their words in their tooltips and for
    /// VoiceOver): Decay's and Waterfall's together, then Band's, then Replay's.
    case pictureDecay
    case pictureBand
    case pictureReplay
    /// The window's title hidden.
    case noTitle
    /// Then one button more at each step: Reset's, then Clear's.
    case pictureReset
    case pictureClear
    /// Last recording's picture smaller in macOS 26's look, where the link said GIF before Record gave up its words.
    case shortLink
    case pictureRecord
    case pictureTraces
    /// Every button its picture alone, Peaks' last.
    case picturePeaks
    /// The gaps between the buttons narrower, all alike (the toolbar would leave some out, and those buttons touch).
    case narrowGaps
    /// Each button's outline snug around its picture, the pointer's and pen's too: the narrowest windows,
    /// with the Last recording link too.
    case snugPictures

    /// The buttons with words, in the order they show their pictures alone as the room runs out.
    enum Worded: Int, CaseIterable {
      case decay, waterfall, band, replay, reset, clear, record, traces, peaks
    }

    /// How many of the buttons with words show their pictures alone at this step, the first in `Worded`'s order.
    var pictures: Int {
      switch self {
      case .full, .shortClear, .shortDecay, .shortTraces, .shortTitle, .tracesTogether, .narrowLink: 0
      case .pictureDecay: 2
      case .pictureBand: 3
      case .pictureReplay, .noTitle: 4
      case .pictureReset: 5
      case .pictureClear, .shortLink: 6
      case .pictureRecord: 7
      case .pictureTraces: 8
      case .picturePeaks, .narrowGaps, .snugPictures: 9
      }
    }

    /// `button` shows its picture alone at this step.
    func pictureAlone(_ button: Worded) -> Bool { pictures > button.rawValue }

    /// The Last recording link says GIF.
    var linkShort: Bool { self >= .shortLink }

    /// Last recording's picture is three times as wide as tall.
    var linkWide: Bool { self < .narrowLink }

    /// The window's title: in full, short (`shortTitle`) or hidden.
    var title: TitleRoom { self < .shortTitle ? .full : self < .noTitle ? .short : .none }
    enum TitleRoom { case full, short, none }

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
  }
  private var toolbarFit = ToolbarFit.full
  /// The title bar's width that isn't items' or gaps' (the window's buttons, its title at its narrowest, the edges),
  /// with the title shown and without: grown when the toolbar had to leave an item or a gap out after all. Measured on
  /// macOS 27 in the app's own look (`AppDelegate.toolbarSweep`), every item a view of the app's own: the toolbar lays
  /// out an AppKit-bordered button 2 points narrower than one of these, and Pointer, Pen and Side List were those.
  private var titleBarReserve = startingReserve
  /// In macOS 26's look more: the toolbar keeps more room around its platters (the same sweep there). The window's
  /// own title is hidden: the title is an item of the toolbar (`WindowTitleView`), counted with the items.
  private static let startingReserve: CGFloat = ToolbarLook.glass ? 97 : 81

  /// The button with words that `worded` names: the narrower the window, the more of them show their pictures alone.
  private func wordedButton(_ worded: ToolbarFit.Worded) -> ToolbarButton {
    switch worded {
    case .reset: resetButton
    case .decay: traces.decayButton
    case .waterfall: waterfallButton
    case .clear: clearPeaksButton
    case .band: bandButton
    case .replay: replayButton
    case .record: recordButton
    case .traces: traces.togetherButton
    case .peaks: peaksButton
    }
  }

  /// The Last recording link as "GIF", in a title bar short of room.
  private var lastGIFShort = false

  /// The items as `fit` has them (the window's title aside).
  private func showItems(_ fit: ToolbarFit) {
    showWords(fit)
    traces.short = fit >= .shortTraces
    traces.together = fit >= .tracesTogether
    for item in window.toolbar?.items ?? [] where ToolbarPlan.isGap(item.itemIdentifier) {
      let gap = ToolbarPlan.gapWidth(item.itemIdentifier, narrow: fit >= .narrowGaps)
      if let width = item.view?.constraints.first(where: { $0.firstAttribute == .width }), width.constant != gap {
        width.constant = gap
      }
    }
  }

  /// The words and pictures as `fit` has them, the Trace buttons aside: changed while measuring too (nothing is hidden
  /// or shown for it).
  private func showWords(_ fit: ToolbarFit) {
    if lastGIFShort != fit.linkShort {
      lastGIFShort = fit.linkShort
      // The recording's picture has no words to give up: in macOS 26's look it's smaller from here on, its segment
      // no wider than the words GIF were. A GIF in the making's words go with its size (`LastRecordingButton`).
      lastGIFButton.small = ToolbarLook.glass && lastGIFShort
    }
    if lastGIFButton.wide != fit.linkWide { lastGIFButton.wide = fit.linkWide }
    let clear = fit >= .shortClear ? "Clear" : "Clear Peaks"
    if clearPeaksButton.title != clear { clearPeaksButton.title = clear }
    let decay = fit >= .shortDecay ? "Decay" : "Max Decay"  // VoiceOver still says Max Decay
    if traces.decayButton.title != decay { traces.decayButton.title = decay }
    for worded in ToolbarFit.Worded.allCases {
      let position: NSControl.ImagePosition = fit.pictureAlone(worded) ? .imageOnly : .imageLeading
      let button = wordedButton(worded)
      if button.imagePosition != position { button.imagePosition = position }
      (button.superview as? OutlinedToolbarItem)?.snug = fit >= .snugPictures
    }
    // The rest of the plan's buttons, those with their pictures alone, snug as well.
    for member in ToolbarPlan.members {
      (toolbarEntry(member.id)?.button?.superview as? OutlinedToolbarItem)?.snug = fit >= .snugPictures
    }
  }

  /// The toolbar's items' width as `fit` shows them, with the gaps between them: short of room, the toolbar leaves the
  /// gaps out first and the buttons touch, so the next step comes before that.
  private func itemsWidth(_ fit: ToolbarFit) -> CGFloat { itemWidths(fit).reduce(0) { $0 + $1.width } }

  /// Each item's share of `itemsWidth`, by its name, in the toolbar's order.
  private func itemWidths(_ fit: ToolbarFit) -> [(name: String, width: CGFloat)] {
    guard let toolbar = window.toolbar else { return [] }
    fitting += 1
    defer { fitting -= 1 }
    let shown = toolbarFit
    showWords(fit)
    defer { showWords(shown) }
    // In macOS 26's look there are no gaps of the app's: the toolbar leaves its own room between two items.
    let between = ToolbarLook.glass ? Self.glassSpacing : 0
    // The title as `fit` shows it, whether its item is in the toolbar now or not.
    let title: [(name: String, width: CGFloat)] =
      fit.title == .none ? [] : [(NSToolbarItem.Identifier.windowTitle.rawValue, between + titleView.width(fit.title == .short ? .short : .full))]
    return title + toolbar.items.compactMap { item in
      let id = item.itemIdentifier
      guard id != .windowTitle else { return nil }
      if ToolbarPlan.isGap(id) { return (id.rawValue, ToolbarPlan.gapWidth(id, narrow: fit >= .narrowGaps)) }
      guard id != .flexibleSpace else { return nil }
      if id == .traces {
        return (id.rawValue, between + traces.rowWidth(together: fit >= .tracesTogether, short: fit >= .shortTraces))
      }
      // A platter as the system draws it (`GlassSegments.drawnWidth`), anything else at its fitting size.
      let width = (item.view as? GlassSegments)?.drawnWidth() ?? item.view?.fittingSize.width ?? 0
      // The link, with no glass, gets a place of its own kind from the toolbar: no room beside it, 38 points at least
      // (measured on macOS 27).
      if ToolbarLook.glass, id == .lastGIF { return (id.rawValue, max(width - 3, 38)) }
      return (id.rawValue, between + width)
    }
  }

  /// Above 0 while the toolbar is measured or fitted: the buttons' words change for it, and that asks for no fit.
  /// Last recording takes its sizes meanwhile without making its picture again (`LastRecordingButton.measuring`).
  private var fitting = 0 {
    didSet { lastGIFButton.measuring = fitting > 0 }
  }
  /// A fit asked by a button's width change is queued: more such changes meanwhile ask for no other.
  private var fitQueued = false
  /// Whether Record shows a recording (Stop), and until when fits a button's width asks for wait, while Stop's
  /// segment settles (`updateGIFControls`).
  private var recordingShown = false
  /// What Record last showed while recording: its time and whether ⌥ was down (`updateGIFControls`).
  private struct RecordShown: Equatable {
    var optionDown: Bool
    var time: String
  }
  private var recordShown: RecordShown?
  private var refitsHeldUntil = Date.distantPast
  static let stopSettles: TimeInterval = 1.6
  /// How many times the toolbar was fitted, and asked to be by a button's width: for the showcase's check.
  private var fitPasses = 0
  private var fitAsks = 0

  /// The window's width and the items' widths at the step it was last fitted to, to say what made the step change
  /// where the width didn't.
  private var lastFitted: (width: CGFloat, fit: ToolbarFit, items: [(name: String, width: CGFloat)])?

  /// The title bar's buttons fitted to the window: the first step that leaves every item in it. The window's narrowest
  /// follows what its items need at their narrowest.
  private func fitToolbar() {
    guard window.toolbar != nil else { return }
    fitPasses += 1
    fitting += 1
    defer { fitting -= 1 }
    let narrowest = itemsWidth(ToolbarFit.allCases[ToolbarFit.allCases.count - 1]) + titleBarReserve
    if abs(narrowest - toolbarNarrowest) >= 1 {
      toolbarNarrowest = narrowest
      updateWindowShape()
    }
    let width = window.frame.width
    var chosen = ToolbarFit.allCases[ToolbarFit.allCases.count - 1]
    for fit in ToolbarFit.allCases {
      let reserve = titleBarReserve
      let margin: CGFloat = fit < toolbarFit ? 12 : 0  // back to more words only with a little room to spare
      if itemsWidth(fit) + reserve + margin <= width {
        chosen = fit
        break
      }
    }
    // Another step at the same width: an item's width changed. Said, with what changed, so a change that shows
    // nothing (1.8.0: steps came and went at a steady width) can be found.
    if chosen != toolbarFit, let last = lastFitted, last.width == width, last.fit == toolbarFit {
      let now = itemWidths(toolbarFit)
      let changed = now.compactMap { item -> String? in
        let before = last.items.first { $0.name == item.name }?.width
        guard before.map({ abs($0 - item.width) >= 0.5 }) ?? true else { return nil }
        return "\(item.name) \(before.map { "\(Int($0.rounded()))" } ?? "new") → \(Int(item.width.rounded()))"
      } + last.items.filter { old in !now.contains { $0.name == old.name } }.map { "\($0.name) gone" }
      Self.log.notice(
        "toolbar: another step at the same \(Int(width)) points, as items changed: \(changed.joined(separator: ", "), privacy: .public)")
    }
    apply(chosen)
    lastFitted = (width, toolbarFit, itemWidths(toolbarFit))
  }

  /// The toolbar as `fit` has it, checked once it has laid its items out (a moment after: a block queued at once can
  /// come before the layout).
  private func apply(_ fit: ToolbarFit) {
    fitting += 1
    defer { fitting -= 1 }
    if fit != toolbarFit {
      Self.log.notice(
        "toolbar: \(String(describing: fit), privacy: .public) at \(Int(self.window.frame.width)) points (was \(String(describing: self.toolbarFit), privacy: .public))")
      toolbarFit = fit
      showItems(fit)
      showTitle()
    }
    // A check of the step taken, once the toolbar has laid it out. One pending for the same step and width stays:
    // fits coming more often than the check's wait cancelled every check, and with them the next step and the
    // widening (1.8.0, recording in a narrow window).
    let width = window.frame.width
    if let pending = fitCheck, pending.fit == toolbarFit, pending.width == width { return }
    fitCheck?.work.cancel()
    let check = DispatchWorkItem { [weak self] in
      self?.fitCheck = nil
      self?.checkToolbarFit(at: width)
    }
    fitCheck = (check, toolbarFit, width)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: check)
  }
  private var fitCheck: (work: DispatchWorkItem, fit: ToolbarFit, width: CGFloat)?

  /// After the toolbar laid its items out: one moved to its » menu after all, or a gap left out, means its room was
  /// less than reckoned: the reserve grows to say so, and the next step is taken. All in at a width where they barely
  /// fit: the reserve comes down as far as that shows it can (never below where it starts). Not read off a window that
  /// isn't shown.
  private func checkToolbarFit(at width: CGFloat) {
    guard window.isVisible, !window.isMiniaturized, let toolbar = window.toolbar else { return }
    // Resized since (a zoom's animation going on): what the toolbar shows is for another width, fitted again instead.
    guard window.frame.width == width else { return fitToolbarSoon() }
    window.layoutIfNeeded()
    guard let visible = toolbar.visibleItems else { return }
    let movedOut = toolbar.items.contains { $0.itemIdentifier != .flexibleSpace && !visible.contains($0) }
    guard movedOut else {
      widening?.cancel()
      widening = nil
      let room = window.frame.width - itemsWidth(toolbarFit)
      titleBarReserve = max(Self.startingReserve, min(titleBarReserve, room))
      // Widened before, no recording running, and everything would fit at the width it had with the room the widening
      // found the toolbar needs: back to it (a GIF's words while it was saved took more room than its picture, a
      // moment). Against the title bar's starting room it narrowed back mid-recording and widened again, over and over.
      if let before = widenedFrom,
        let end = Self.wideningEnds(
          recording: gifs.isRecording, itemsWidth: itemsWidth(ToolbarFit.allCases[ToolbarFit.allCases.count - 1]),
          reserve: widenedReserve, before: before)
      {
        if end == .narrowBack {
          DispatchQueue.main.async { [weak self] in self?.narrowBackAfterWidening() }
        } else {
          // Not going back, and no recording to keep the room for: the window keeps its width, but no longer as its
          // narrowest. Left raised, it couldn't be narrowed until the app restarted. Narrowed past what the buttons
          // need, they give way step by step again, and widen it only at the last.
          Self.log.notice("toolbar: the widening's room let go at \(Int(self.window.frame.width)) points")
          widenedFrom = nil
          widenedTo = nil
          titleBarReserve = reserveBeforeWidening
          fitToolbarSoon()
        }
      }
      return
    }
    guard let next = ToolbarFit(rawValue: toolbarFit.rawValue + 1) else {
      // Left out at the last step: widened only if still so a moment later. Right after a save, Last recording's
      // words while the GIF was written measured 157 points and its picture, a moment after, 121, and the window went
      // from 700 to 913 points for that moment.
      guard widening == nil else { return }
      let wait = DispatchWorkItem { [weak self] in
        guard let self else { return }
        self.widening = nil
        guard let toolbar = self.window.toolbar, let visible = toolbar.visibleItems else { return }
        let out = toolbar.items.contains { $0.itemIdentifier != .flexibleSpace && !visible.contains($0) }
        if out { self.widenForLeftOut(visible) }
      }
      widening = wait
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: wait)
      return
    }
    // At most a little more than the title bar's buttons and title could take: a glitch costs a step, no more.
    let reserve = window.frame.width - itemsWidth(toolbarFit) + 8
    titleBarReserve = min(max(titleBarReserve, reserve), 160)
    Self.log.notice(
      "toolbar: an item or gap left out at \(String(describing: self.toolbarFit), privacy: .public), \(Int(self.window.frame.width)) points: reserve \(Int(reserve))")
    apply(next)  // the next step at least, whatever the reckoning says
  }

  /// Items still left out at the last step: the window wider by what they take, on its screen, and its narrowest with
  /// it, so no » menu stays (1.8.0: in Liquid Glass at 690 points Stop's platter and Side List went to one while
  /// recording, the toolbar laying the items out about 50 points wider than they measure). The room the title bar
  /// keeps comes back down once everything is in with room to spare (`checkToolbarFit`).
  private func widenForLeftOut(_ visible: [NSToolbarItem]) {
    guard let toolbar = window.toolbar, !window.styleMask.contains(.fullScreen) else { return }
    // Narrower than its own narrowest, as a frame the other look saved can be (480 points, where Liquid Glass needs
    // 711): out to that narrowest first, which is no widening. Widened from there, the whole room it added was taken
    // for the title bar's, and the window couldn't be narrowed again until the app restarted (805 points).
    let least = window.frameRect(forContentRect: NSRect(origin: .zero, size: window.contentMinSize)).width
    if let frame = Self.outToNarrowest(window.frame, least: least, visible: window.screen?.visibleFrame) {
      Self.log.notice(
        "toolbar: the window out to its narrowest, \(Int(frame.width)) points, from \(Int(self.window.frame.width))")
      toolbarSetWidth = frame.width
      window.setFrame(frame, display: true, animate: false)
      fitToolbarSoon()
      return
    }
    let between = ToolbarLook.glass ? Self.glassSpacing : 0
    let out = toolbar.items.filter { $0.itemIdentifier != .flexibleSpace && !visible.contains($0) }
    let more =
      out.reduce(CGFloat(0)) { $0 + ((($1.view as? GlassSegments)?.drawnWidth() ?? $1.view?.fittingSize.width) ?? 0) + between }
      + 8
    var frame = window.frame
    frame.size.width = (frame.width + more).rounded(.up)
    if let screen = window.screen?.visibleFrame {
      frame.size.width = min(frame.width, screen.width)
      frame.origin.x = min(frame.minX, screen.maxX - frame.width)
    }
    if widenedFrom == nil { reserveBeforeWidening = titleBarReserve }
    titleBarReserve = min(frame.width - itemsWidth(toolbarFit), 300)
    widenedReserve = titleBarReserve
    let before = widenedFrom ?? window.frame
    Self.log.notice(
      "toolbar: \(out.map(\.label).joined(separator: ", "), privacy: .public) still left out at \(String(describing: self.toolbarFit), privacy: .public), \(Int(self.window.frame.width)) points: the window widened to \(Int(frame.width))")
    toolbarSetWidth = frame.width
    window.setFrame(frame, display: true, animate: false)
    widenedFrom = before
    widenedTo = window.frame
    fitToolbarSoon()
  }

  /// The window's frame before `widenForLeftOut` widened it, to put back: nil when it wasn't, or once the person
  /// resized it. Its width alone came back before, and a window docked at the screen's right edge, moved left to widen,
  /// stayed there (1.8.0).
  private var widenedFrom: NSRect?
  /// The frame the widening gave the window: moved since, it's where the person put it, and its left edge stays.
  private var widenedTo: NSRect?
  /// A save of the window's place waiting for its size to settle.
  private var placeSave: DispatchWorkItem?
  /// The room the title bar needed beside the items when the widening measured it (about 50 points, 59 with Stop).
  private var widenedReserve: CGFloat = 0
  /// The title bar's room before the widening, which it goes back to once the widening lets go of its own.
  private var reserveBeforeWidening = startingReserve
  /// The width the toolbar last gave the window itself (`widenForLeftOut`, `narrowBackAfterWidening`): a resize to
  /// any other is the person's.
  private var toolbarSetWidth: CGFloat?
  /// A widening waiting to see the items still left out.
  private var widening: DispatchWorkItem?

  /// The recording that made the buttons need more room stopped: the window back to the width it had, its left edge
  /// where it is, the title bar's room as it started, the toolbar fitted again. The width only came for the
  /// recording, and a window widened for good broke a tiled or docked layout (1.8.0).
  private func narrowBackAfterWidening() {
    guard let before = widenedFrom, !gifs.isRecording else { return }
    widenedFrom = nil
    guard window.frame.width > before.width, !window.styleMask.contains(.fullScreen) else { return }
    titleBarReserve = Self.startingReserve
    let frame = Self.narrowedFrame(now: window.frame, before: before, widenedTo: widenedTo)
    widenedTo = nil
    Self.log.notice("toolbar: the window back to \(Int(before.width)) points after the recording it widened for")
    toolbarSetWidth = frame.width
    window.setFrame(frame, display: true, animate: false)
    savePlace()  // the frame kept is this one, not the wide one
    fitToolbarSoon()
  }

  /// The window's place saved (`WindowPlace`), while it's widened for a recording as the frame it narrows back to, so a
  /// quit, a crash or a force quit meanwhile doesn't bring it back wide.
  private func savePlace() {
    guard window.isVisible, !Self.neverShown else { return }
    WindowPlace.save(window, frame: Self.frameToKeep(now: window.frame, widenedFrom: widenedFrom, widenedTo: widenedTo))
  }

  /// The frame a window's place keeps: while it's widened for a recording, the one it narrows back to.
  nonisolated static func frameToKeep(now: NSRect, widenedFrom: NSRect?, widenedTo: NSRect?) -> NSRect {
    guard let before = widenedFrom, now.width > before.width else { return now }
    return narrowedFrame(now: now, before: before, widenedTo: widenedTo)
  }

  /// How a widening ends once everything fits: nil while a recording runs, which keeps it; back to the width from
  /// before where everything fits there (`narrowsBack`); else the window keeps its width and lets go of the widening's
  /// room, so it isn't its narrowest any more.
  enum WideningEnd { case narrowBack, letGo }
  nonisolated static func wideningEnds(recording: Bool, itemsWidth: CGFloat, reserve: CGFloat, before: NSRect)
    -> WideningEnd?
  {
    guard !recording else { return nil }
    return narrowsBack(recording: false, itemsWidth: itemsWidth, reserve: reserve, before: before) ? .narrowBack : .letGo
  }

  /// Whether a window widened for a recording goes back: not while a recording runs (it would widen again at once),
  /// and only when the narrowest step's items and the room the widening found fit the width it had.
  nonisolated static func narrowsBack(recording: Bool, itemsWidth: CGFloat, reserve: CGFloat, before: NSRect) -> Bool {
    !recording && itemsWidth + reserve <= before.width
  }

  /// The frame of a window narrower than its narrowest (`least`), out to that narrowest on its screen; nil where it's
  /// as wide already.
  nonisolated static func outToNarrowest(_ frame: NSRect, least: CGFloat, visible: NSRect?) -> NSRect? {
    guard frame.width < least - 0.5 else { return nil }
    var out = frame
    out.size.width = least.rounded(.up)
    if let visible {
      out.size.width = min(out.width, visible.width)
      out.origin.x = max(visible.minX, min(out.minX, visible.maxX - out.width))
    }
    return out
  }

  /// The frame a widened window goes back to: its width from before, and its left edge from before too unless the
  /// person moved it since the widening (`widenedTo`), so a window docked at the screen's right edge goes back to it.
  nonisolated static func narrowedFrame(now: NSRect, before: NSRect, widenedTo: NSRect?) -> NSRect {
    var frame = now
    frame.size.width = before.width
    if let widened = widenedTo, widened.origin == now.origin { frame.origin.x = before.minX }
    return frame
  }

  /// The toolbar fitted again once it has laid out what changed.
  private func fitToolbarSoon() {
    DispatchQueue.main.async { [weak self] in self?.fitToolbar() }
    // And once the size has stopped changing (a zoom animates through the widths between): fitted for the last one.
    settleFit?.cancel()
    let settle = DispatchWorkItem { [weak self] in self?.fitToolbar() }
    settleFit = settle
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: settle)
  }
  private var settleFit: DispatchWorkItem?

  /// The link's place in the toolbar, right of Record, put in or taken out.
  private func showLastGIFItem(_ shown: Bool) { showInToolbar(.lastGIF, shown) }

  /// The last recording's file, if it's still there: said if it isn't.
  private func lastRecording() -> URL? {
    guard case .link(let url) = lastGIFState.shown else { return nil }
    guard FileManager.default.fileExists(atPath: url.path) else {
      view.flash("Couldn't find \(url.lastPathComponent). It may have been moved or deleted.")
      return nil
    }
    return url
  }

  /// Opens the latest GIF where it plays (`LastRecordingOpener`): once a press, the button's picture dimmed until the
  /// app that plays it has it.
  @objc func openLastGIF(_ sender: Any?) {
    lastGIFButton.endAttention()  // found: by its button, the menu or its shortcut
    guard let url = lastRecording() else { return }
    recordingOpener.press(url)
  }

  /// The last recording's opener, the button following it.
  private lazy var recordingOpener: LastRecordingOpener = {
    let opener = LastRecordingOpener()
    opener.changed = { [weak self] in
      guard let self else { return }
      self.showLastGIFState(pulsing: false)
      // Shown now: the app the recording opens in may take the Mac's attention for seconds.
      self.lastGIFButton.superview?.displayIfNeeded()
      self.lastGIFButton.segments?.displayIfNeeded()
    }
    opener.failed = { [weak self] _, error in self?.view.flash("Couldn't open the GIF. \(error.localizedDescription)") }
    return opener
  }()

  // MARK: Last recording's menu

  /// The menu an Option-click or a right-click on Last recording shows (`RecordingMenu`): nil with no recording. Its
  /// first item names the app a click opens the recording in, as the tooltip does.
  func lastRecordingMenu() -> NSMenu? {
    guard case .link(let url) = lastGIFState.shown else { return nil }
    return RecordingMenu.menu(viewer: LastRecordingOpener.viewer(for: url)?.name, target: self) { item in
      switch item {
      case .openInViewer: #selector(openLastGIF(_:))
      case .showInFinder: #selector(showLastGIFInFinder(_:))
      case .copyFileName: #selector(copyLastGIFName(_:))
      case .copyFullPath: #selector(copyLastGIFPath(_:))
      case .copyAnimatedGIF, .separator: #selector(copyLastGIFAnimated(_:))
      }
    }
  }

  @objc func showLastGIFInFinder(_ sender: Any?) {
    guard let url = lastRecording() else { return }
    Self.clickLog.notice("Last recording: shown in Finder")
    NSWorkspace.shared.activateFileViewerSelecting([url])
  }

  @objc func copyLastGIFName(_ sender: Any?) {
    guard case .link(let url) = lastGIFState.shown else { return }
    copyText(url.lastPathComponent, said: "Copied the file name, \(url.lastPathComponent).")
  }

  @objc func copyLastGIFPath(_ sender: Any?) {
    guard case .link(let url) = lastGIFState.shown else { return }
    copyText(url.path, said: "Copied the full path of \(url.lastPathComponent).")
  }

  private func copyText(_ text: String, said: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    view.flash(said)
  }

  /// Copy Animated GIF: the GIF itself, as a file and as GIF data.
  @objc func copyLastGIFAnimated(_ sender: Any?) {
    guard let url = lastRecording() else { return }
    let access = Preferences.saveFolder.open()  // the pasteboard gives the file on to the app it's pasted in
    defer { access.close() }
    guard let data = try? Data(contentsOf: url) else {
      view.flash("Couldn't read \(url.lastPathComponent).")
      return
    }
    RecordingMenu.copyAnimated(url, data: data)
    view.flash(GIFController.copiedNote(bytes: data.count))
  }

  // MARK: Presenting

  @objc func togglePointer(_ sender: Any?) { setTool(view.tool == .pointer ? .none : .pointer) }
  @objc func togglePen(_ sender: Any?) { setTool(view.tool == .pen ? .none : .pen) }

  /// The pointer or the pen takes the mouse (clicks no longer tap the analyzer), or neither.
  private func setTool(_ tool: ScreenView.Tool) {
    if tool != .none { stopEscape() }
    if tool != .pen { view.clearInk() }
    view.tool = tool
    pointerButton.state = tool == .pointer ? .on : .off
    penButton.state = tool == .pen ? .on : .off
    if tool != .none { window.makeFirstResponder(view) }  // for Esc
  }

  // MARK: Peak hold

  /// The Peaks menu's items, the Peaks button's and the View menu's: None; the peak hold's peaks as Labels or a Box,
  /// and Custom Labels… (a window, not a choice); tinySA Markers; then Side List, the list beside the screen, on or off
  /// with any of them; and last the sounds' items (`soundItems`), unless `sounds` is false (the Peaks button's menu
  /// puts them after its Clear Peaks).
  static func peaksItems(sounds: Bool = true) -> [NSMenuItem] {
    func item(_ title: String, _ action: Selector, _ shortcut: Shortcut, tag: Int = 0) -> NSMenuItem {
      let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
      shortcut.apply(to: item)
      item.tag = tag
      return item
    }
    let custom = item("Custom Labels…", #selector(showCustomLabels(_:)), .customLabels)
    custom.toolTip = "Shows how to add and remove custom labels"
    let own = item("tinySA Markers", #selector(choosePeaks(_:)), .tinySAMarkers, tag: Self.ownMarkers)
    own.toolTip = Self.ownMarkersTip
    let side = item("Side List", #selector(toggleSideList(_:)), .sideList)
    side.toolTip = Self.sideListTip
    let pause = item("Pause Peaks", #selector(togglePausePeaks(_:)), .pausePeaks)
    pause.toolTip = Self.pauseTip
    let spurs = NSMenuItem(title: "Check for tinySA Spurs", action: #selector(checkForSpurs(_:)), keyEquivalent: "")
    spurs.keyEquivalentModifierMask = []
    spurs.toolTip = Self.spursTip
    return [item("None", #selector(choosePeaks(_:)), .noPeaks, tag: -1), .separator()]
      + PeakDisplay.allCases.enumerated().map { i, display in
        item(display.menuTitle, #selector(choosePeaks(_:)), display.shortcut, tag: i)
      }
      + [custom, .separator(), spurs, .separator(), own, .separator(), side, pause]
      + (sounds ? soundItems() : [])
  }

  /// The Peaks menus' last items: Peak Sounds, on or off, and Edit Sounds…, after a separator.
  static func soundItems() -> [NSMenuItem] {
    let toggle = NSMenuItem(title: "Peak Sounds", action: #selector(togglePeakSounds(_:)), keyEquivalent: "")
    Shortcut.peakSounds.apply(to: toggle)
    toggle.toolTip = SettingsView.peakSoundsTip
    let edit = NSMenuItem(title: "Edit Sounds…", action: #selector(editPeakSounds(_:)), keyEquivalent: "")
    edit.toolTip = "Opens Settings › Peak Sounds"
    edit.keyEquivalentModifierMask = []
    return [.separator(), toggle, edit]
  }

  /// Peaks › Peak Sounds: the peaks' sounds on or off, as Settings › Peak Sounds › Peak sounds.
  @objc func togglePeakSounds(_ sender: Any?) {
    Preferences.peakSounds.toggle()
    view.flash(Preferences.peakSounds ? "Peak sounds on." : "Peak sounds off.")
  }

  /// The speaker beside Peaks as Peak Sounds is, from wherever it was turned on or off: on, filled and with its waves,
  /// or off, a speaker crossed out.
  func updatePeakSoundsButton() { Self.showPeakSounds(Preferences.peakSounds, on: peakSoundsButton) }

  /// `button` as Peak Sounds `on` has it: on, with the speaker's waves, or off, the speaker crossed out. Only what
  /// changed is set, so a segment isn't laid out again for nothing.
  static func showPeakSounds(_ on: Bool, on button: ToolbarButton) {
    let state: NSControl.StateValue = on ? .on : .off
    if button.state != state { button.state = state }
    let image = speaker(on: on)
    if button.image !== image { button.image = image }
  }

  /// The speaker's two pictures, each made once for the look. In macOS 26's look the system's two differ in size, and
  /// the toolbar is fitted again as one takes the other's place (`ToolbarButton.widthChanged`).
  static func speaker(on: Bool) -> NSImage? {
    let key = "\(on) \(ToolbarLook.glass)"
    if let made = speakers[key] { return made }
    let image = ToolbarLook.symbol(on ? "speaker.wave.2" : "speaker.slash")
    speakers[key] = image
    return image
  }
  private static var speakers: [String: NSImage] = [:]

  /// Peaks › Edit Sounds…: Settings › Peak Sounds.
  @objc func editPeakSounds(_ sender: Any?) { SettingsWindow.shared.showSounds() }

  /// Check for tinySA Spurs' tooltip.
  static let spursTip =
    "Raises the tinySA's attenuation (LEVEL › ATTENUATE) by 10 dB for a few sweeps, then puts it back. Signals the "
    + "tinySA makes itself change level, and their rows are struck through in the side list."

  /// The Peaks button's menu: `peaksItems`, then Clear Peaks, then the sounds' items (`soundItems`).
  static func peaksMenu() -> NSMenu {
    let menu = NSMenu(title: "Peaks")
    for item in peaksItems(sounds: false) { menu.addItem(item) }
    // The toolbar's Clear Peaks, enabled as it is (`validateMenuItem`).
    let clear = NSMenuItem(title: "Clear Peaks", action: #selector(clearPeakHold(_:)), keyEquivalent: "")
    Shortcut.clearPeaks.apply(to: clear)
    clear.toolTip = clearPeaksTip
    menu.addItem(clear)
    for item in soundItems() { menu.addItem(item) }
    return menu
  }

  /// View › Larger Text (⌘+, ⌘=) and Smaller Text (⌘−): the side list's text a step larger or smaller, up to Large and
  /// down to Small, kept in the settings. With the list hidden the setting changes all the same, for when it shows,
  /// and the window says so.
  @objc func largerListText(_ sender: Any?) { stepListText(Preferences.sideListTextSize.larger) }
  @objc func smallerListText(_ sender: Any?) { stepListText(Preferences.sideListTextSize.smaller) }

  private func stepListText(_ size: SideListTextSize?) {
    guard let size else { return NSSound.beep() }
    Preferences.sideListTextSize = size
    updatePeakHold()
    if !listShown { view.flash("The side list's text is \(size.name) now.", for: 2.5) }
  }

  /// Pause Peaks' tooltip, the menu item's and the side list's button's.
  static let pauseTip =
    "Stops new peaks from being picked up. The peaks already there go on as usual, and each drops off when Peak "
    + "hold time says. Resume Peaks picks up new ones again."

  /// Peaks › Pause Peaks and Resume Peaks (⌥P), and the side list's Pause and Play: the app's peak hold picking up
  /// no new peaks, or picking them up again (`PeakHold.paused`). Not kept: every launch starts going. Not with tinySA Markers, whose held trace the tinySA keeps itself.
  @objc func togglePausePeaks(_ sender: Any?) {
    guard Preferences.peakHold, !Preferences.analyzerMarkers else { return NSSound.beep() }
    peakHold.paused.toggle()
    peakList.paused = peakHold.paused
    if !listShown {
      view.flash(peakHold.paused ? "Peaks paused. \(Shortcut.pausePeaks.text) resumes them." : "Peaks resumed.")
    }
  }

  /// Side List's tooltip.
  static let sideListTip =
    "Shows every peak since the app started in a list beside the screen, with Labels, Box or tinySA Markers. You can "
    + "sort it and save it as a CSV file."

  /// Peaks › Side List: the list beside the screen on or off, kept in the settings.
  @objc func toggleSideList(_ sender: Any?) {
    Preferences.sideList.toggle()
    updatePeakHold()
  }

  /// Clear Peaks' tooltip: the toolbar's button and the Peaks menu's item.
  private static let clearPeaksTip =
    "Clears the held peaks and starts again from the next sweep. With tinySA Markers, restarts Trace 2's Max Hold."

  /// The Peaks menu's tag for the analyzer's own markers.
  private static let ownMarkers = -2
  private static let ownMarkersTip =
    "Marks the peaks Peak hold would label with the tinySA's markers instead, as many as set in Settings, up to 8, "
    + "and turns off the markers with no peak to mark. Trace 2 holds their peaks in Max Hold, so the markers and their "
    + "readouts are green. Each of its levels stays the Peak hold time after the trace last reached it, as a label "
    + "does, and Clear Peaks starts it over. Max Decay moves to Trace 3 meanwhile, hidden under a 1-minute Peak hold "
    + "time" + programsReadTraceTwo + ". On the tinySA: MARKER for markers, TRACE › CALC › MAX HOLD for a held trace."
  #if STORE_EDITION
    private static let programsReadTraceTwo = ""
  #else
    private static let programsReadTraceTwo = ", and programs reading Trace 2 (data 1) get its held levels"
  #endif
  private var ownMarkersTip: String { Self.ownMarkersTip }

  /// Peaks › Custom Labels…: how they work, and Turn On Labels where Peaks is None or tinySA Markers.
  @objc func showCustomLabels(_ sender: Any?) {
    let labels = CustomLabels.shared
    labels.turnOnLabels = { [weak self] in
      let item = NSMenuItem()
      item.tag = PeakDisplay.allCases.firstIndex(of: .labels) ?? 0
      self?.choosePeaks(item)
    }
    labels.show()
  }

  /// The Peaks button's menu below it (pressed with VoiceOver, say).
  @objc private func showPeaksMenu(_ sender: ToolbarButton) {
    sender.showMenu()
  }

  /// A choice from the Peaks button's menu: the hold off, or on, its peaks shown that way; or the analyzer's own
  /// markers on the highest peaks in its place. One goes off as the other comes on, the analyzer's markers turned off
  /// for the app's peaks or for None.
  @objc func choosePeaks(_ sender: NSMenuItem) {
    // While a program holds the analyzer, choices that would send it marker commands are locked.
    if let lock = programLock, sender.tag == Self.ownMarkers || Preferences.analyzerMarkers {
      return view.flash(lock)
    }
    // A choice made (not one cancelled) isn't brought back with Trace 1.
    if sender.tag == Self.ownMarkers {
      // What Peaks goes back to once the markers are gone (deleted at the tinySA): the window's peaks, also when they
      // were off only for Trace 1, or None. Not this same choice again.
      if !Preferences.analyzerMarkers {
        Preferences.peaksBeforeMarkers = Preferences.peakHold || peaksOffForTraceOne != nil
      }
      peaksOffForTraceOne = nil
      showOwnMarkers()
      return
    }
    guard PeakDisplay.allCases.indices.contains(sender.tag) else {
      peaksOffForTraceOne = nil
      if Preferences.analyzerMarkers { hideOwnMarkers() }
      Preferences.peakHold = false
      return
    }
    let display = PeakDisplay.allCases[sender.tag]
    // tinySA Screen's peaks follow Trace 1 live: made live first when it isn't (asked), else nothing changes.
    let show = { [weak self] in
      guard let self else { return }
      self.peaksOffForTraceOne = nil
      if Preferences.analyzerMarkers { self.hideOwnMarkers() }
      self.showPeaks(display)
    }
    if askForTraceOne(then: show) { return }
    show()
  }

  /// The window's choice of the analyzer's own markers, told to a feeder that follows it (`FeedMarkers`).
  private func tellFeeder(markers on: Bool) {
    #if !STORE_EDITION
      FeedMarkers.want(on)
    #endif
  }

  /// Whether the analyzer's own markers can be had from here: turned on over USB, by the feeder that follows the
  /// window's choice (`FeedMarkers`), or by borrowing the analyzer from its feeder.
  private var ownMarkersAvailable: Bool {
    status.tunable || status.feederMarkers != nil || (status.borrowable && status.lends)
  }

  /// The analyzer's markers on the highest peaks (as many as Settings labels), the app's peak hold off. Over USB, or
  /// from a feeder that lends the analyzer, the app turns them on; a feeder that follows the window's choice is told,
  /// and shows its own.
  private func showOwnMarkers() {
    guard ownMarkersAvailable else {
      view.flash(ownMarkersUnavailable)
      return
    }
    let peaksBefore = Preferences.peakHold
    markersRequest += 1
    let request = markersRequest
    setupKeeper.activeMarker.markerOn()
    heldMarkers.offOnItsWay = nil
    leaveHeldTraceOff = false
    markersSeen.startOver()
    markersGone.startOver()
    markersOffUntil = nil  // an "off" asked before is superseded
    markersOffPending = false
    markersOffTries = 0
    Preferences.peakHold = false
    Preferences.analyzerMarkers = true
    tellFeeder(markers: true)
    guard status.feederMarkers == nil else { return }
    // Borrowed from a feeder: the live trace, as before (starting a held trace over would borrow the analyzer again
    // every Peak hold time).
    guard status.feeder == nil else {
      return turnOnOwnMarkers(holding: false, request: request, peaksBefore: peaksBefore, quietly: true)
    }
    // Trace 2 holds the markers' peaks and Trace 3 takes Max Decay, unless either is the person's own: on at the
    // analyzer in a mode other than Max Decay, or than the markers' own Max Hold where they hold them now.
    sendForMarkers(AnalyzerMarkers.holdRead) { [weak self] listed in
      guard let self, self.markersRequest == request, Preferences.analyzerMarkers else { return }
      // Not read (no answer): taken for free, as before (the commands after it fail the same way).
      let inUse = AnalyzerMarkers.inUse((try? listed.get()) ?? [], held: Preferences.markersHeldOn)
      self.turnOnOwnMarkers(holding: inUse.isEmpty, inUse: inUse, request: request, peaksBefore: peaksBefore)
    }
  }

  /// The analyzer's markers on, on as many of its highest peaks as Settings labels (eight at most): held on trace 2,
  /// each level kept the Peak hold time (`HeldMarkers`), Max Decay moved to trace 3 (hidden while peaks are kept for under a minute),
  /// or (`holding` false: a trace in use, `inUse`, or a feeder's analyzer) following the live trace. Trace 2 is marked
  /// the app's before the commands go: another choice coming before they're done still puts both traces back with the
  /// markers. Max Decay put right after (`applyDecayRule`).
  private func turnOnOwnMarkers(
    holding: Bool, inUse: [Int] = [], request: Int, peaksBefore: Bool, quietly: Bool = false
  ) {
    let count = max(Preferences.peakCount, 1)
    let before = Preferences.markersHeldOn
    // The markers are peaks kept: Max Decay hidden under a 1-minute Peak hold time, or as the Max Decay button chose
    // (`decayHidden`). Held before, and a trace the person's own since: what they held put back, but that trace (not
    // through a feeder's borrow).
    let hidden = decayHidden
    let (held, commands) = AnalyzerMarkers.turnOn(
      count, holding: holding, inUse: inUse, before: quietly ? nil : before, hidingDecay: hidden)
    markersSent = (count, held)
    if held != nil { Preferences.markersHeldOn = held }
    sendForMarkers(commands, changesLayout: true) { [weak self] result in
      guard let self else { return }
      guard case let .failure(error) = result else {
        self.setupKeeper.followed(commands, ours: true)  // trace 2 held, Max Decay on trace 3
        guard self.markersRequest == request, Preferences.analyzerMarkers else { return }
        Preferences.markersHeldOn = held
        self.heldMarkers.trackingAgain()  // as turned on, the tinySA tracks them until the app places them
        self.followHeldMarkers()
        self.updatePeakHold()  // Clear Peaks for the held trace
        self.applyDecayRule(announce: false)
        if !holding, !quietly {
          self.view.flash(Self.inUseNote(inUse))
        } else if Preferences.saysOnlyEightMarked(count) {
          self.view.flash("The tinySA has \(AnalyzerMarkers.count) markers, so only its 8 highest peaks are marked.")
        }
        return
      }
      self.view.flash("Couldn't turn on the tinySA's markers. \(error)")
      // Not on: the menu mustn't say they are, with nothing showing. The app's peaks as they were, unless another
      // choice came meanwhile (even this same one again).
      guard self.markersRequest == request, Preferences.analyzerMarkers else { return }
      Preferences.markersHeldOn = before  // not held there: a hold restart or markers turned on at the tinySA later
      Preferences.analyzerMarkers = false
      Preferences.peakHold = peaksBefore
      tellFeeder(markers: false)
      self.setupKeeper.mayHaveChanged()  // some of the commands may have gone: read before Max Decay is put right
      self.applyDecayRule(announce: false)
    }
  }

  /// The count and held trace the analyzer's markers were last turned on with: sent again when Settings changes the
  /// count.
  private var markersSent: (count: Int, held: Int?)?

  /// The analyzer's markers as Settings has them while they're on (over USB): on as many peaks as it labels. Held on
  /// Trace 2, the app places them and lets Trace 2's levels go (`HeldMarkers`); otherwise they're sent again when the
  /// count changes.
  private func followMarkersSettings() {
    followHeldMarkers()
    guard Preferences.analyzerMarkers, status.feederMarkers == nil else { return }
    let count = max(Preferences.peakCount, 1)
    if let sent = markersSent {
      if sent.count != count, programLock == nil, status.settable {
        markersSent = (count, sent.held)
        if Preferences.saysOnlyEightMarked(count) {
          view.flash("The tinySA has \(AnalyzerMarkers.count) markers, so only its 8 highest peaks are marked.")
        }
        // Placed by the app: it follows the count itself.
        guard !heldMarkers.isRunning else { return }
        // Another count: the markers again, the held trace kept with what it holds.
        sendForMarkers(AnalyzerMarkers.on(count, holdingOn: sent.held, startingOver: false))
      }
    } else {
      markersSent = (count, Preferences.markersHeldOn)  // on from before this launch, as Settings had them
    }
  }

  /// The app places the tinySA's markers while they're chosen and hold their peaks on Trace 2, over USB with no feeder
  /// (`HeldMarkers`), with Settings' Peak hold time, Number of peaks, peak rule and the List's order.
  private func followHeldMarkers() {
    let chosen = Preferences.analyzerMarkers && Preferences.markersHeldOn == AnalyzerMarkers.holdTrace
    guard chosen, status.feederMarkers == nil, status.feeder == nil, status.instrument == .tinySA else {
      // Still chosen (a feeder's pictures, the tinySA gone a moment): the markers the app set are handed back later.
      return heldMarkers.stop(keepingHandBack: chosen)
    }
    heldMarkers.run(
      HeldMarkers.Settings(
        window: Preferences.peakWindow, count: max(Preferences.peakCount, 1), rule: Preferences.peakRule(),
        order: Preferences.peakListOrder, reversed: Preferences.peakListReversed))
  }

  /// The analyzer's held trace started over (Clear Peaks): its markers on the peaks since. Not while a program holds
  /// the analyzer, nor where the app can't set it.
  private func startMarkersHoldOver() {
    guard Preferences.analyzerMarkers, Preferences.markersHoldTrace, programLock == nil, status.settable,
      status.feederMarkers == nil, status.feeder == nil
    else { return }
    guard let held = Preferences.markersHeldOn else { return }
    let markers = heldMarkers
    let reference = referenceHold
    markers.startedOver()  // nothing worked out before it written after it
    listedMarkers = ListedMarkers()  // where the markers were, and since when, was the cleared peaks'
    sendForMarkers(AnalyzerMarkers.startOver(held)) { result in
      guard case .success = result else { return }
      markers.startedOver()
      reference.markersStartedOver()  // the room their readouts had, AUTO's again
    }
  }

  /// The analyzer's markers off: the app's peaks, or none, in their place. A moment's grace, as its next pictures may
  /// still show them (longer through a feeder, which lends the analyzer or turns them off between its sweeps); a feeder
  /// that follows the window's choice is told, and turns every marker off.
  private func hideOwnMarkers() {
    markersRequest += 1
    markersSeen.startOver()
    markersGone.startOver()
    markersOffPending = false
    markersOffTries = 0
    markersOffRetry = .distantPast
    Preferences.analyzerMarkers = false
    markersGoneBy = Date().addingTimeInterval(status.feeder == nil ? 5 : 15)
    tellFeeder(markers: false)
    // A feeder that follows the choice turns them off, its word waited for (`markersInTheWay`), through a borrow of the
    // analyzer too (its "off" ends the wait). One that says "off" already while markers show (turned on by a click on
    // the picture, the choice back to these before it looked again) may not hear of it: if they still show a moment
    // later (a feeder that applies each writing of the choice has them off by then), the app turns them off itself,
    // from a feeder that lends the analyzer.
    if status.feederMarkers != nil {
      if status.feederMarkers == "off", markersOnScreen, status.settable, status.lends {
        markersOffPending = true
        markersOffRetry = Date().addingTimeInterval(3)
        return
      }
      markersOffUntil = markersGoneBy.addingTimeInterval(MarkersWait.longest)
      return
    }
    // The app's own command otherwise, waited for; sent once it can be, if another program has the analyzer now, or its
    // menu is open.
    if menuHoldsOff { view.flash("The tinySA's markers turn off once its menu is closed.") }
    guard status.settable, !menuHoldsOff else {
      markersOffPending = true
      return
    }
    sendMarkersOff()
  }

  /// The app's own command turning the analyzer's markers off (over USB, or through a borrow from a feeder that lends
  /// it), its peaks waiting until it's done.
  private func sendMarkersOff() {
    let request = markersRequest
    markersOffUntil = markersGoneBy.addingTimeInterval(MarkersWait.longest)
    let held = Preferences.markersHeldOn
    let leaveOff = leaveHeldTraceOff
    leaveHeldTraceOff = false
    heldMarkers.stop()
    markersSent = nil
    let commands = AnalyzerMarkers.off(holding: held)
    let session = session
    let markers = heldMarkers
    let quitting = quitNowChosen
    markers.offOnItsWay = commands
    let send = {
      session.send(commands) { [weak self] result in
        // Dropped by a quit right after it: sent as the tinySA is let go (`beforeLetGo`).
        if case .failure(.unavailable) = result, quitting.isSet {} else { markers.offOnItsWay = nil }
        DispatchQueue.main.async { self?.markersOffSent(commands, held: held, leaveOff: leaveOff, request, result) }
      }
    }
    if held != nil { setupKeeper.layout.changing(send) } else { send() }
  }

  /// The app's own "off" for the analyzer's markers answered (`sendMarkersOff`): their held traces followed back, Max
  /// Decay on Trace 2 hidden or shown as the Peaks chosen in their place have it (left off, `leaveOff`, when the person
  /// turned it off under the markers), or sent again once it can be.
  private func markersOffSent(
    _ commands: [String], held: Int?, leaveOff: Bool, _ request: Int, _ result: Result<[String], AnalyzerError>
  ) {
    if case .success = result {
      if held != nil, !Preferences.analyzerMarkers { Preferences.markersHeldOn = nil }
      setupKeeper.followed(commands, ours: true)  // Trace 2 back in Max Decay, Trace 3 off again
      if !Preferences.analyzerMarkers {
        if DecayRule.afterMarkersOff(hidByPerson: leaveOff, held: held) {
          applyDecayRule(announce: false)
        } else {
          decayRule.done(hidden: decayHidden, markers: false)  // the person's own off stays
        }
      }
    }
    if case let .failure(error) = result {
      if case .unavailable = error, markersRequest == request, !Preferences.analyzerMarkers,
        markersOffTries < 3, status.feeder == nil || status.lends
      {
        // The analyzer wasn't there for it (lent, a keypad open on it, a feeder slow to lend): sent again once it
        // can be, so the markers don't stay on and switch the menu back; a while later each time, three times at
        // most (the analyzer isn't asked of its feeder over and over).
        markersOffTries += 1
        markersOffPending = true
        markersOffRetry = Date().addingTimeInterval(10 * Double(markersOffTries))
        if markersOffTries == 1 {
          view.flash("Couldn't turn off the tinySA's markers yet. They'll turn off when the tinySA is available. \(error)")
        }
      } else {
        markersOffTries = 0
        view.flash("Couldn't turn off the tinySA's markers. \(error)")
      }
    } else if markersRequest == request {
      markersOffTries = 0
    }
    if markersRequest == request { markersOffUntil = nil }  // off now (or failed: markers on the screen tell)
    peaksChanged(peakHold.state)
  }

  /// An "off" the app couldn't send yet: sent once it can (a status it can set the analyzer from, from a feeder that
  /// lends it, no keypad open), unless a feeder that follows the choice turns them off itself or the analyzer's markers
  /// were chosen again.
  private func sendPendingOff(keypad: Bool, send: Bool = true) {
    guard markersOffPending, programLock == nil else { return }  // nothing sent to an analyzer a program holds
    // Nothing to send: the analyzer's markers chosen again, a following feeder that's yet to turn them off ("on"), one
    // that says "off" with none on the screen, or a feeder that doesn't lend the analyzer (the off can't be sent; its
    // markers then count after the grace). One that says "off" while they show won't turn them off: the app still does.
    if Preferences.analyzerMarkers || status.feederMarkers == "on"
      || (status.feederMarkers == "off" && !markersOnScreen && liveCover == .graph)  // none, on the whole graph
      || (status.feeder != nil && !status.lends)
    {
      markersOffPending = false
    } else if send, status.settable, status.feeder == nil || status.lends, !keypad, !menuHoldsOff,
      Date() >= markersOffRetry
    {
      markersOffPending = false
      markersGoneBy = max(markersGoneBy, Date().addingTimeInterval(status.feeder == nil ? 5 : 15))
      sendMarkersOff()
    }
  }

  /// The tinySA's menu is open: its last marker isn't turned off under it. With no marker chosen, its MARKER › MODIFY
  /// MARKERS locks it up, and the marker is chosen again only once the menu is closed (`leaveAMarkerChosen`).
  private var menuHoldsOff: Bool {
    liveCover == .menu && status.feeder == nil && setupKeeper.activeMarker.applies
  }

  /// The tinySA left with a marker chosen after the app turned its last one off (`ActiveMarker`), if that's owed: with
  /// each picture of the graph, once the app has the tinySA to itself and nothing is recording, whose pictures it would
  /// hold up for a second or two.
  private func leaveAMarkerChosen() {
    let marker: ActiveMarker = setupKeeper.activeMarker
    guard marker.due(), !choosingMarker, status.tunable, status.settable, status.feeder == nil, status.note == nil,
      programLock == nil, automation?.sessions.all.isEmpty ?? true, !settingUp, !startGate.waiting, !markersOffPending,
      markerCommandsOut == 0, session.recorder.recordingCount == 0
    else { return }
    choosingMarker = true
    // Marker 1 is on for a moment: not taken for one turned on at the tinySA.
    markersIgnoredUntil = max(markersIgnoredUntil ?? .distantPast, Date().addingTimeInterval(5))
    let session = session
    let automation: Automation? = automation
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      marker.mend { session.recorder.recordingCount == 0 && (automation?.sessions.all.isEmpty ?? true) }
      DispatchQueue.main.async { self?.choosingMarker = false }
    }
  }
  private var choosingMarker = false

  private var ownMarkersUnavailable: String {
    if let feeder = status.feeder {
      if !status.lends {
        return "\(feeder) is using the tinySA and doesn't lend it, so \(Edition.name) can't change its markers."
      }
      return status.note.map { "\(feeder) can't lend the tinySA right now. \($0)" }
        ?? "The tinySA's markers need a tinySA Ultra."
    }
    #if STORE_EDITION
      return "The tinySA's markers need a tinySA Ultra connected by USB."
    #else
      return "The tinySA's markers need a tinySA Ultra connected by USB, or a program that sends its pictures "
        + "and lends it."
    #endif
  }

  /// Until when markers on the analyzer's screen are taken for ones just turned off, not ones turned on there.
  private var markersGoneBy = Date.distantPast
  /// Pictures in a row with the analyzer's markers on its graph.
  private var markersSeen = MarkersSeen()
  /// Pictures in a row with none of the analyzer's markers while they're chosen, and the question to the analyzer.
  private var markersGone = MarkersGone()
  /// The app's own commands for the markers on their way (`sendForMarkers`), and until when the next sweep may still
  /// draw them as they left them.
  private var markerCommandsOut = 0
  private var markersBackBy = Date.distantPast
  /// The check at launch is under way, from the analyzer found to its question answered (or none to ask): markers on
  /// the screen aren't counted meanwhile, so Peak hold stays chosen while the question is open.
  private var launchCheckOpen = false {
    didSet { gate { $0.launchCheckOpen = launchCheckOpen || launchCheckHeldForQuit } }
  }
  /// The check at launch answered Not Now by a quit: the markers go on waiting while the quit does (a quit question
  /// open while programs use the tinySA), and the check is asked again if that's cancelled (`quitCancelled`).
  private var launchCheckHeldForQuit = false {
    didSet { gate { $0.launchCheckOpen = launchCheckOpen || launchCheckHeldForQuit } }
  }
  /// Don't ask again ticked on the check at launch's question that a quit answered: not saved, as the person didn't
  /// answer, but ticked again when it's asked again.
  private var launchCheckTicked = false
  /// The measurement whose markers show (MEASURE on at the analyzer), while they do: not the person's own markers, so
  /// the Peaks menu stays as it is. Nil while none is known.
  private var markersMeasurement: String?
  /// The panel being read to tell a measurement's markers from the person's.
  private var markersChecking = false
  /// The latest picture shows the analyzer's markers on its graph (where they count, `ownMarkersAvailable`, or on a
  /// tinySA Ultra's screen).
  private var markersOnScreen = false
  /// The app's peaks were chosen while another program had the analyzer: its markers are turned off once the app can
  /// (a status it can set the analyzer from), unless a feeder that follows the choice has it by then.
  private var markersOffPending = false
  /// The "off" sent again after the analyzer wasn't there for it: how many times in a row, and not before when next.
  private var markersOffTries = 0
  private var markersOffRetry = Date.distantPast
  /// When the window last said why the app's peaks wait for markers it can't turn off.
  private var markersNotOursSaid = Date.distantPast

  /// The analyzer's markers on its screen where the app can't turn them off (a feeder that neither follows the
  /// window's choice nor lends the analyzer): its peaks wait while they show, and the window says why, once a minute
  /// at most.
  private func markersNotOurs() {
    guard Preferences.peakHold, !Preferences.analyzerMarkers, Date().timeIntervalSince(markersNotOursSaid) > 60 else {
      return
    }
    markersNotOursSaid = Date()
    let whose =
      status.feeder.map { "The tinySA's markers are on, and \($0) is using the tinySA" }
      ?? "The tinySA's markers are on"
    view.flash("\(whose). Peak hold pauses while markers show.")
  }
  /// Counts the choices of the analyzer's markers or not: a late answer to one that a newer choice followed is passed
  /// over.
  private var markersRequest = 0

  /// The analyzer's markers, on its screen or not. On while the app's peaks show, after two pictures with them (turned
  /// on at the analyzer, by a click on the picture, or by the program that feeds the pictures): the app's peaks go off,
  /// so the two never show together, the Peaks menu says the analyzer's markers are on, and it takes them back. A
  /// feeder that follows the window's choice may take a few seconds to turn its markers off: they count once it says
  /// it has.
  private func analyzerMarkersShown(_ shown: Bool) {
    let now = Date()
    // Markers the app waits for to go off (its own command, a following feeder's "off", through a borrow too), or still
    // means to turn off (an "off" to be sent again), aren't new ones.
    let goingOff =
      markersOffPending || markersOffUntil.map({ now < $0 }) == true || markersIgnoredUntil.map({ now < $0 }) == true
    let verdict = markersSeen.count(
      MarkersSeen.Picture(
        shown: shown, programHolds: programLock != nil,
        peaksChosen: Preferences.peakHold && !Preferences.analyzerMarkers, goingOff: goingOff,
        launchCheckOpen: launchCheckOpen, fed: status.feeder != nil, feederSays: status.feederMarkers,
        goneBy: markersGoneBy, mayBeMeasure: measureWatch.mayBeMeasure),
      now: now)
    if verdict != .passedOver, !shown { markersMeasurement = nil }
    guard verdict == .own else { return }
    // A measurement's markers (MEASURE) aren't the person's choice of markers: said, the Peaks menu left as it is.
    // Told by the screen's left panel, read off the main thread.
    guard markersMeasurement == nil, !markersChecking else { return }
    guard status.feeder == nil, let screen = session.recorder.latestSnapshot()?.snapshot else {
      return switchToOwnMarkers()
    }
    markersChecking = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let measurement = AnalyzerSetup.panel(on: screen)?.measurement
      DispatchQueue.main.async {
        guard let self else { return }
        self.markersChecking = false
        guard self.markersSeen.pictures >= 2, Preferences.peakHold, !Preferences.analyzerMarkers,
          !self.launchCheckOpen, !self.measureWatch.mayBeMeasure
        else { return }
        guard let measurement = measurement ?? self.measureWatch.measuring else { return self.switchToOwnMarkers() }
        self.markersMeasurement = measurement
        self.advise(
          .measurement, "MEASURE \(measurement) is running on the tinySA. Peak hold pauses while its markers show.",
          fix: "Turn MEASURE Off"
        ) { [weak self] in self?.setUp([.measure, .markers], by: .reset) }
      }
    }
  }

  /// The person's own markers on at the analyzer: the Peaks menu switches to them, the window's peaks off, to come back
  /// once the markers are gone (`ownMarkersGone`).
  private func switchToOwnMarkers() {
    setupKeeper.activeMarker.markerOn()
    Preferences.peaksBeforeMarkers = Preferences.peakHold
    markersGone.startOver()
    Preferences.peakHold = false
    Preferences.analyzerMarkers = true
    tellFeeder(markers: true)
    view.flash("The tinySA's markers are on, so Peak hold is off. To turn it back on, use the Peaks menu.")
  }

  /// The pictures in a row with none of the analyzer's markers while they're chosen (`MarkersGone`). Only over USB on a
  /// tinySA Ultra's screen, the app in charge (no program holding the analyzer or at work in a session, no feeder, no
  /// set-up or check at launch under way, no span being set), the graph shown whole (no menu or keypad over it, not
  /// zero span or the signal generator as last read), and not while the app's own marker commands are on their way or
  /// were sent a moment ago (`sendForMarkers`), nor while markers go off. After two, the analyzer is asked.
  private func ownMarkersGone(_ shown: Bool, cover: ScreenState, ultra: Bool) {
    let now = Date()
    guard Preferences.analyzerMarkers else {
      _ = markersGone.count(MarkersGone.Picture(shown: shown, markersChosen: false), now: now)
      return
    }
    let known = setupKeeper.state
    let inCharge =
      ultra && status.instrument != .nanoVNA && status.feeder == nil && status.feederMarkers == nil && status.tunable
      && status.note == nil && programLock == nil && (automation?.sessions.all.isEmpty ?? true) && !settingUp
      && !launchCheckOpen && !launchCheckHeldForQuit && !bands.settingSpan
    // The app's own placing (`HeldMarkers`) turns every marker off while there's no peak to mark.
    let settling =
      markerCommandsOut > 0 || now < markersBackBy || now < markersGoneBy || markersOffPending || heldMarkers.noneOn
      || markersOffUntil.map({ now < $0 }) == true || markersIgnoredUntil.map({ now < $0 }) == true
    let verdict = markersGone.count(
      MarkersGone.Picture(
        shown: shown, graphWhole: cover == .graph && known.zeroSpan != true && known.output != true,
        markersChosen: Preferences.analyzerMarkers, inCharge: inCharge, settling: settling),
      now: now)
    guard verdict == .ask, let ask = markersGone.asking else { return }
    // Which markers are on, from the analyzer itself (`marker` cuts no sweep): a marker the picture can't tell (at the
    // graph's edge, say) keeps the menu as it is. With the app's markers holding their peaks on its Trace 2, whether
    // that trace is on too (`trace`).
    let request = markersRequest
    let held = Preferences.markersHeldOn
    let commands = held != nil ? ["marker", "trace"] : ["marker"]
    session.send(commands) { [weak self] result in
      DispatchQueue.main.async {
        guard let self, self.markersGone.wants(ask) else { return }
        guard self.markersRequest == request, Preferences.analyzerMarkers, self.programLock == nil else {
          return self.markersGone.startOver()
        }
        let replies = (try? result.get()) ?? []
        let answer =
          replies.count == commands.count
          ? MarkersGone.answer(marker: replies[0], trace: held != nil ? replies[1] : nil, held: held ?? 0) : .unknown
        Self.log.notice(
          "the tinySA's markers chosen, none on the graph for two pictures: the tinySA says \(String(describing: answer), privacy: .public)\(answer == .noneOn || answer == .hidden ? ", Peaks goes back" : "", privacy: .public)"
        )
        switch answer {
        case .noneOn: self.switchBackFromOwnMarkers(hidden: false)
        case .hidden: self.switchBackFromOwnMarkers(hidden: true)
        case .stillOn, .unknown: self.markersGone.stays(ask, now: Date())
        }
      }
    }
  }

  /// The analyzer's markers chosen in the Peaks menu are gone from it (deleted at the tinySA, or on its Trace 2 turned
  /// off: `hidden`): Peaks goes back to what it was before them (`peaksBeforeMarkers`), as choosing that does, and the
  /// window says so. Their held trace is put back as it was (Trace 2 in Max Decay, Trace 3 off), and every marker left
  /// off and not tracking. The window's peaks
  /// wait for Trace 1 when it isn't live, as they do when chosen.
  private func switchBackFromOwnMarkers(hidden: Bool) {
    let peaksBack = Preferences.peaksBeforeMarkers
    let held = Preferences.markersHeldOn ?? AnalyzerMarkers.holdTrace
    peaksOffForTraceOne = nil
    // Their trace turned off by the person: put back as it was, Trace 2 in Max Decay but left off.
    leaveHeldTraceOff = hidden
    hideOwnMarkers()
    guard peaksBack else {
      Preferences.peakHold = false
      return view.flash(MarkersGone.note(hidden: hidden, peaksBack: false, held: held), for: 6)
    }
    let display = Preferences.peakDisplay
    if let problem = traces.traceOneProblem {
      peaksOffForTraceOne = display  // back once Trace 1 is live (`followTraceOne`)
      let what = hidden ? "The tinySA's markers don't show with Trace \(held) off" : "The tinySA's markers are off"
      advise(.traceOne, "\(what), and Trace 1 is \(problem), so Peak hold is off.", fix: "Make Trace 1 Live") {
        [weak self] in
        self?.makeTraceOneLive { self?.showPeaks(display) }
      }
      return
    }
    showPeaks(display)
    view.flash(MarkersGone.note(hidden: hidden, peaksBack: true, held: held), for: 6)
  }

  /// Commands for the analyzer's markers while they're chosen (turned on, placed again, their held trace started over):
  /// while they're on their way, and a moment after (`MarkersGone.settle`: the next sweep draws the markers as they
  /// left them), pictures with none don't count as the markers gone. `done` gets the replies, on the main thread.
  /// `changesLayout`: they move Max Decay between Traces 2 and 3, queued through `SetupKeeper.layout`, so the rule's
  /// switch worked out before them isn't sent after them.
  private func sendForMarkers(
    _ commands: [String], changesLayout: Bool = false,
    done: @escaping (Result<[String], AnalyzerError>) -> Void = { _ in }
  ) {
    markerCommandsOut += 1
    let session = session
    let send = {
      session.send(commands) { [weak self] result in
        DispatchQueue.main.async {
          guard let self else { return }
          self.markerCommandsOut -= 1
          self.markersSettled()
          done(result)
        }
      }
    }
    if changesLayout { setupKeeper.layout.changing(send) } else { send() }
  }

  /// What the window says when the markers follow the live trace because Traces 2 or 3 are the person's (`inUse`).
  private static func inUseNote(_ inUse: [Int]) -> String {
    let numbers = inUse.map(String.init).joined(separator: " and ")
    let traces = inUse.count > 1 ? "Traces \(numbers) are" : "Trace \(inUse.first ?? 2) is"
    return "\(traces) already in use on the tinySA, so the markers follow the live trace and don't hold peaks."
  }

  /// The analyzer's markers may be drawn again a moment from now (the app's commands done, a span set): pictures with
  /// none don't count as the markers gone until then.
  private func markersSettled() {
    markersBackBy = max(markersBackBy, Date().addingTimeInterval(MarkersGone.settle))
  }

  @objc func togglePeakHold(_ sender: Any?) {
    // Turning the analyzer's markers off would reach an analyzer a program holds.
    if !Preferences.peakHold, Preferences.analyzerMarkers, let lock = programLock { return view.flash(lock) }
    guard !Preferences.peakHold else {
      peaksOffForTraceOne = nil
      Preferences.peakHold = false
      return
    }
    let show = { [weak self] in
      guard let self else { return }
      self.peaksOffForTraceOne = nil
      if Preferences.analyzerMarkers { self.hideOwnMarkers() }
      Preferences.peakHold = true
    }
    if askForTraceOne(then: show) { return }
    show()
  }

  @objc func clearPeakHold(_ sender: Any?) {
    // The side list too: it starts again from scratch.
    peakList.clear()
    inputFlags.clearRows()
    peakList.inputWarnings = [:]
    peakList.spurFindings.clear()
    spurSpan = nil
    // With the analyzer's markers holding their peaks on its trace 2, that trace starts over, and markers the person
    // moved are the app's to place again.
    if Preferences.analyzerMarkers, Preferences.markersHoldTrace {
      heldMarkers.release(why: "Clear Peaks")
      startMarkersHoldOver()
      return
    }
    peakHold.reset()
  }

  // MARK: The analyzer's waterfall

  /// The waterfall as the latest picture of the graph whole showed it (nil before one, or on another analyzer's screen).
  private var waterfall: Waterfall?
  /// The waterfall asked on or off with its button, until a picture shows it so (`WaterfallAsking`).
  private var waterfallWanted: WaterfallAsking?

  /// The analyzer's waterfall can be turned on and off from here: a tinySA Ultra's screen over USB, the analyzer the
  /// app's (not a program's, nor a feeder's).
  private var waterfallAvailable: Bool {
    waterfall != nil && status.feeder == nil && status.settable && programLock == nil
      && status.instrument != .nanoVNA
  }

  @objc func toggleWaterfall(_ sender: Any?) {
    guard waterfallAvailable, waterfall != nil else {
      NSSound.beep()
      if let programLock { view.flash(programLock) }
      updateWaterfallButton()
      return
    }
    if waterfallWanted != nil {
      waterfallWanted?.clickedAgain(at: Date())
      updateWaterfallButton()
      return
    }
    // While the analyzer is paused, DISPLAY's second button is SINGLE SWEEP, not WATERFALL: not pressed then.
    session.send(["status"]) { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        if case .success(let replies) = result, replies.first?.lowercased().contains("paused") == true {
          self.view.flash(
            "Can't change the waterfall while the tinySA is paused. To resume sweeping, press PAUSE on the tinySA "
              + "or click Reset.")
          return
        }
        guard self.waterfallWanted == nil, self.waterfallAvailable, let waterfall = self.waterfall else { return }
        self.waterfallWanted = WaterfallAsking(on: waterfall == .off, at: Date())
        self.pressWaterfall()
        self.updateWaterfallButton()
      }
    }
  }

  /// A picture with the graph whole: its waterfall, and the next press where the one asked for isn't there yet (once a
  /// picture drawn after the last press shows it hasn't come), four at most, ten seconds at most.
  private func waterfallSeen(_ seen: Waterfall?, at time: Date) {
    if let seen { waterfall = seen }
    guard let wanted = waterfallWanted else { return updateWaterfallButton() }
    switch wanted.next(seen: seen, at: time, now: Date()) {
    case .wait:
      return
    case .done:
      waterfallWanted = nil
      updateWaterfallButton()
    case .giveUp:
      waterfallWanted = nil
      view.flash("The tinySA's waterfall didn't change. Use DISPLAY › WATERFALL on the tinySA to turn it on or off.")
      updateWaterfallButton()
    case .press:
      guard waterfallAvailable else {
        waterfallWanted = nil
        return updateWaterfallButton()
      }
      pressWaterfall()
    }
  }

  /// DISPLAY › WATERFALL pressed once at the analyzer, as a finger would.
  private func pressWaterfall() {
    guard waterfallWanted != nil else { return }
    waterfallWanted?.pressSent()
    session.send(Waterfall.press) { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        if case let .failure(error) = result {
          self.waterfallWanted = nil
          self.view.flash("Couldn't change the tinySA's waterfall. \(error)")
        } else {
          self.waterfallWanted?.pressDone(at: Date())
        }
        self.updateWaterfallButton()
      }
    }
  }

  /// Pressed in while the waterfall is on (or asked on); dimmed where it can't be changed from here. Each set only when
  /// it changes: this runs with every picture, and a tooltip set again would go from under the pointer.
  private func updateWaterfallButton() {
    let on = waterfallWanted?.on ?? (waterfall.map { $0 != .off } ?? false)
    let state: NSControl.StateValue = on ? .on : .off
    if waterfallButton.state != state { waterfallButton.state = state }
    let enabled = waterfallAvailable || waterfallWanted != nil
    if waterfallButton.isEnabled != enabled { waterfallButton.isEnabled = enabled }
    let tip =
      Shortcut.tip(
        .waterfall,
        "Turns the tinySA's waterfall on or off. The waterfall is the scrolling history of recent sweeps under the "
          + "graph, the strongest signals brightest. On the tinySA, tap the screen and choose DISPLAY › WATERFALL.")
      + (waterfallAvailable ? "" : (programLock.map { "\n\n" + $0 } ?? ""))
    if waterfallButton.toolTip != tip { waterfallButton.toolTip = tip }
  }

  // MARK: Max Decay

  /// The title bar's Max Decay button, its menu form and View › Max Decay: Max Decay's trace (Trace 2, or Trace 3 while
  /// the tinySA's markers hold their peaks on Trace 2) hidden while it shows, else shown, with `trace N view off|on`
  /// alone, which restarts nothing. The choice is kept (`DecayRule.Choice`), so the rule, Reset and the check at launch
  /// leave it as it is until the Peaks choice changes or, while peaks are kept, Peak hold time crosses 1 minute. Said
  /// over the picture when it can't be done.
  @objc func toggleMaxDecay(_ sender: Any?) {
    switch traces.decay.click {
    case .busy: break
    case .refused(let why): view.flash(why, for: 6)
    case .set(let hidden): setMaxDecay(hidden: hidden)
    }
    traces.updateDecay()  // a click turns the button on or off at once: back as the tinySA shows it, or as asked
  }

  /// Max Decay's trace hidden or shown as the person chose, the choice kept and the rule noted as acted on with it, so
  /// the look that the choice's own change of the settings asks for does nothing. Not done (a keypad open, a trace in
  /// another mode, no answer): the choice and the rule put back as they were, and said why.
  private func setMaxDecay(hidden: Bool) {
    let before = (choice: Preferences.decayChoice(), rule: decayRule)
    let kept = traces.keptTrace()
    let n = AnalyzerTraces.decayTrace(keeping: kept)
    Preferences.setDecayChoice(DecayRule.Choice(hidden: hidden, basis: decayBasis))
    decayRule.done(hidden: hidden, markers: Preferences.analyzerMarkers)
    let chosen = decayRule
    traces.decayAsked = hidden
    Self.log.notice("Max Decay \(hidden ? "hidden" : "shown", privacy: .public) with its button, on Trace \(n)")
    let keeper = setupKeeper!
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let done = keeper.decay(hidden: hidden, keeping: kept, viewOnly: true, for: "the Max Decay button")
      DispatchQueue.main.async {
        guard let self else { return }
        self.traces.decayAsked = nil
        let what = "Couldn't \(hidden ? "hide" : "show") Max Decay."
        let failure: String?
        switch done {
        case .switched, .already: failure = nil
        case .leftAlone(let trace): failure = DecayButton.otherMode(trace: n, trace)
        case .failed(let reason): failure = "\(what) \(reason)"
        case .superseded: failure = "\(what) The tinySA's markers moved it meanwhile. Click Max Decay again."
        }
        guard let failure else { return }
        if self.decayRule == chosen { self.decayRule = before.rule }
        Preferences.setDecayChoice(before.choice)
        self.view.flash(failure, for: 6)
      }
    }
  }

  /// View › Hold Peaks For: the item's tag is the seconds (0: until cleared).
  @objc func setPeakWindow(_ sender: NSMenuItem) {
    Preferences.defaults.set(sender.tag, forKey: Preferences.Key.peakWindow)
  }

  /// The peak hold on or off, and its settings, as the preferences say.
  private func updatePeakHold() {
    let on = Preferences.peakHold
    peaksButton.state = on ? .on : .off
    showClearPeaks(on || (Preferences.analyzerMarkers && Preferences.markersHoldTrace))
    view.peakColor = Preferences.peakColor.color
    peaksShown.note(Preferences.peakDisplay, at: Date())
    if replay == nil { view.peakReadouts = Preferences.peakDisplay.window }  // a replay's as they were then
    // The side list, with the app's peaks or the tinySA's markers: numbered as the box and the markers are, its time
    // marking custom labels with Labels, which have no numbers.
    let markers = Preferences.analyzerMarkers
    peakList.source = markers ? .markers : .peaks
    ringRows()  // the rows are the other list's now
    peakList.numbered = markers || Preferences.peakDisplay == .box
    if peakList.textSize != Preferences.sideListTextSize { peakList.textSize = Preferences.sideListTextSize }
    showList(Preferences.sideList)
    let sideState: NSControl.StateValue = Preferences.sideList ? .on : .off
    if sideListButton.state != sideState { sideListButton.state = sideState }
    view.peakLabelColor = Preferences.peakLabelColor.color
    view.peakTimes24 = Preferences.peakTimes24
    if peakList.hours24 != Preferences.peakTimes24 { peakList.hours24 = Preferences.peakTimes24 }
    let settings = (Preferences.peakWindow, Preferences.peakCount)
    if peakSettings.map({ $0.0 != settings.0 || $0.1 != settings.1 }) ?? true {
      peakSettings = settings
      peakHold.peakCount = settings.1
      peakHold.window = settings.0
    }
    peakHold.rule = Preferences.peakRule()  // from the next frame, as the count
    if on, peakFrames == nil {
      peakHold.reset()  // nothing from before it went off (a frame it took just as it did)
      let hold = peakHold
      let session = session
      let checking = spurGate
      peakFrames = session.onFrame { snapshot, time in
        // Not while the attenuation check runs: the raised floor and the spurs it lifts aren't held.
        guard !checking.running else { return }
        if session.status.instrument != .nanoVNA { hold.add(snapshot, at: time) }  // a VNA's trace isn't a spectrum
      }
    } else if !on, let token = peakFrames {
      session.removeFrameHandler(token)
      peakFrames = nil
      peakHold.reset()
    }
    // Paused only while the app's peaks show: None or tinySA Markers ends it.
    if !on, peakHold.paused { peakHold.paused = false }
    peakList.canPause = on && !Preferences.analyzerMarkers
    if peakList.paused != peakHold.paused { peakList.paused = peakHold.paused }
  }

  // MARK: Traces

  /// A read of the set-up asked for soon: at most one every 3 s, however many programs' commands ask; while a
  /// program's session is open, once they've all ended (a read cuts the sweeps a program reads).
  private var setupReadDue = false
  private var setupReadAfterSessions = false
  /// The panel's RBW, Scan or Gain lines changed, or were first seen (`PanelWatch`): read again from the console where
  /// the app holds the tinySA, exactly and between sweeps, else from the picture (a feeder's, or while a program holds
  /// it), off the main thread.
  private func panelChanged(_ screen: Snapshot) {
    guard setupKeeper != nil else { return }
    // Not more often than what the panel says changes (`PanelRereads`): a change meanwhile read once, when it's due.
    if let wait = panelRereads.wait(now: Date()) {
      panelRereadLater(after: wait)
      return
    }
    // One read at a time: a change while one runs is read once when it ends, from the latest picture.
    panelReads.run((screen, heldMarkers.isRunning, traces.available && programLock == nil))
  }

  /// When the panel's readings are read again (`PanelRereads`), and whether a read is due later.
  private var panelRereads = PanelRereads()
  private var panelRereadDue = false

  /// The panel read again `seconds` from now, from the latest picture then, once however often it's asked meanwhile.
  private func panelRereadLater(after seconds: TimeInterval) {
    guard !panelRereadDue else { return }
    panelRereadDue = true
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
      guard let self else { return }
      self.panelRereadDue = false
      guard let latest = self.session.recorder.latestSnapshot()?.snapshot, ScreenState.of(latest) == .graph else {
        // A menu or a keypad over it: a new span's readings, not known yet, wait for the graph.
        if self.traces.available, self.setupKeeper?.state.rbw == nil { self.panelRereadLater(after: 5) }
        return
      }
      self.panelChanged(latest)
    }
  }

  /// The panel's reads, one at a time (`OneAtATime`): MEASURE's line while the app places the markers (MEASURE turned
  /// on or off at the tinySA itself adds or takes away its line, with no command the set-up follows, and the markers
  /// stand aside while it runs), and the RBW, sweep time and External gain, from the console where the app has it,
  /// else from the picture (a feeder's or a program's), with the Mac's text recognition.
  private lazy var panelReads = OneAtATime<(screen: Snapshot, measuring: Bool, console: Bool)>("tinySA Screen panel") {
    [weak self, keeper = setupKeeper!, markers = heldMarkers] asked in
    if asked.measuring, let panel = AnalyzerSetup.panel(on: asked.screen) { markers.measurementIs(panel.measurement) }
    let before = keeper.state
    let read: AnalyzerSetup.Readings?
    if asked.console {
      read = keeper.readReadings(for: "the panel changed")
    } else {
      read = AnalyzerSetup.readings(on: asked.screen)
      if let read { keeper.panelRead(read) }
    }
    DispatchQueue.main.async {
      guard let self, let again = self.panelRereads.read(before: before, read: read, now: Date()) else { return }
      self.panelRereadLater(after: again)
    }
  }

  private func readSetupSoon(for why: String = "a program's commands") {
    guard !setupReadDue else { return }
    setupReadDue = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
      guard let self else { return }
      self.setupReadDue = false
      guard self.automation?.sessions.all.isEmpty ?? true else {
        self.setupReadAfterSessions = true
        return
      }
      guard self.setupKeeper.isStale else { return }  // read meanwhile, as the menu or a keypad closed
      self.traces.read(for: why)
    }
  }

  /// Programs' sessions changed: the subtitle, the set-up, and the quit question once none is left.
  private func sessionsChanged() {
    updateSubtitle()
    // A program's session opened during the attenuation check: its readings would have the raised floor, and its own
    // attenuation would be overwritten by the check's. The check stops and puts the attenuation back first.
    if spurCheck.running, !(automation?.sessions.all.isEmpty ?? true) {
      endSpurCheck(because: "as a program began using the tinySA")
    }
    if programLock != nil, typing.holdsValue { typing.drop() }  // a value typed for a keypad can't go now
    sessionsChangedForSetup()
    // The quit question asks about programs using the tinySA: with none left, the quit it held goes on.
    if automation?.sessions.all.isEmpty ?? true, quitQuestions.noProgramLeft() {
      Self.log.notice("the quit question answered Quit: no program uses the tinySA any more")
    }
  }

  /// Programs' sessions changed: a read put off while they worked is made once they've all ended.
  private func sessionsChangedForSetup() {
    traces.refresh()
    restoreAfterSpurCheck()  // an attenuation check's, put off while a program held the tinySA
    // The analyzer found while a program held it: Trace 1 and the check at launch once the hold is over.
    if analyzerFoundWaiting, programLock == nil {
      analyzerFoundWaiting = false
      analyzerFound()
    }
    // Peaks or Peak hold time changed while programs had the tinySA: acted on now.
    if programLock == nil, automation?.sessions.all.isEmpty ?? true { followDecayRule() }
    guard setupReadAfterSessions, automation?.sessions.all.isEmpty ?? true else { return }
    setupReadAfterSessions = false
    traces.read(for: "programs' sessions ended")
  }

  /// The analyzer was found while a program held it (or a set-up was under way): what finding it does, done later.
  private var analyzerFoundWaiting = false { didSet { gate { $0.foundWaiting = analyzerFoundWaiting } } }

  /// The start gate changed: said in the log as it opens, with what goes on then.
  private func gate(_ change: (inout StartGate.State) -> Void) {
    guard startGate.update(change) else { return }
    Self.log.notice("the set-up as the tinySA was found is done: the reference level hold, the markers and the unit go on")
  }

  /// A set-up over: the analyzer found meanwhile is set up now (unless a program holds it: then once it's done).
  private func settingUpEnded() {
    settingUp = false
    followDecayRule()  // Peaks or Peak hold time changed while it set up
    guard analyzerFoundWaiting, programLock == nil else { return }
    analyzerFoundWaiting = false
    DispatchQueue.main.async { [weak self] in self?.analyzerFound() }
  }

  /// MEASURE as the panel or the set-up says it: once a measurement has ended, Trace 2, which it left frozen, is let go
  /// (`MeasureWatch.told`), and the marker it left on goes off, where the app has the tinySA to itself.
  private func measurementTold(_ name: String?) {
    measureWatch.told(name) { command, done in
      guard traces.available, programLock == nil, status.feeder == nil, automation?.sessions.all.isEmpty ?? true else {
        return done(false)
      }
      // The tinySA leaves marker 1 on as a measurement ends: not the person's choice of markers, so with the app's own
      // peaks chosen it goes off, and they carry on, Max Decay as it is.
      if Preferences.peakHold, !Preferences.analyzerMarkers {
        leaveHeldTraceOff = true
        hideOwnMarkers()
      }
      session.send([command]) { [weak self] result in
        let taken = (try? result.get()).map { $0.allSatisfy { AnalyzerConsole.refusal($0, to: command) == nil } } ?? false
        done(taken)
        DispatchQueue.main.async {
          Self.log.notice("MEASURE is off: Trace 2, which it left frozen, \(taken ? "let go" : "not let go yet", privacy: .public)")
          if taken { self?.setupKeeper.followed([command], ours: true) }
        }
      }
    }
  }

  /// The measurement the set-up's state last said (MEASURE), as told to the app's markers.
  private var measurementFromSetup: String?

  /// The analyzer's set-up as read or changed: the trace buttons and menus, and the window's peaks with Trace 1.
  private func setupChanged() {
    bands.spanMayHaveChanged()  // the Band menu's checkmark follows the span
    let setup = setupKeeper.state
    // Zero span as the set-up knows it, however it was set: its time axis has no labels to read.
    if let zero = setup.zeroSpan { peakHold.showsTimeAxis = zero }
    peakList.rbw = setup.rbw  // for the list's CSV files and its wideband signals' test
    peakHold.rbw = setup.rbw  // the side list's look at a row's own frequency
    // Another number of points starts the hold over. Only a number read: while the set-up doesn't know it (after a
    // `sweep` that named none), the hold keeps the last, so 450, unknown, then 25 still starts over.
    if let points = setup.span?.points { peakHold.points = points }
    peakList.sweepTime = setup.sweepTime
    AnalyzerInput.shared.externalGain = setup.externalGain  // Settings' input pad
    if AnalyzerInput.shared.rbw != setup.rbw { AnalyzerInput.shared.rbw = setup.rbw }  // Settings › Device
    if AnalyzerInput.shared.sweepTime != setup.sweepTime { AnalyzerInput.shared.sweepTime = setup.sweepTime }
    traces.refresh()
    followTraceOne()
    followOutputMode()
    followTrigger()
    followMultiBand()
    // Another span as the set-up follows it (a `sweep` sent, a band chosen, one set at the tinySA and read): every
    // trace started over, so the markers the person moved are the app's again. The markers' own reads can miss a span
    // changed and put back between them (measured on a tinySA Ultra+ ZS406: 929 MHz for 12 s, the pin kept).
    // MEASURE as the set-up read it from the panel (or followed `measure off`): the app's markers stand aside while it
    // runs. Told as it changes, as the panel's state stays with other changes (an RBW read) after the screen's own panel
    // has said otherwise. A panel that couldn't be read says nothing.
    if let panel = setup.panel, panel.measurement != measurementFromSetup {
      measurementFromSetup = panel.measurement
      heldMarkers.measurementIs(panel.measurement)
      measurementTold(panel.measurement)
    }
    let span = setupKeeper.state.span
    if Self.anotherSpan(spanForPins, span) { heldMarkers.release(why: "another span") }
    // The hold starts over with another span the set-up read (one set at the tinySA, under its menu too), not only
    // once the labels are read: under the menu they weren't, for 87 s, every label at the wrong MHz (bench, 2026-12-15).
    if let span, spansForHold.isNew(span, after: spanForPins) {
      peakHold.readLabelsSoon(timeAxis: span.start == span.stop)
    }
    if span != nil { spanForPins = span }
  }

  /// The span the set-up last knew, for `setupChanged`.
  private var spanForPins: SweepRange?

  private var spansForHold = SpansForHold()

  /// Which spans the set-up reads are new to the peak hold. One the app or a program set started the hold over as it
  /// was set, and the set-up reads it only seconds later: starting over again then took the peaks seen in between off
  /// the picture (7 s after a band was chosen, on a tinySA Ultra+ ZS406).
  struct SpansForHold {
    private var justSet: SweepRange?

    mutating func set(_ span: SweepRange) { justSet = span }

    /// Whether the hold starts over with the span `read`, the set-up having had `was`.
    mutating func isNew(_ read: SweepRange, after was: SweepRange?) -> Bool {
      guard anotherSpan(was, read) else { return false }
      defer { justSet = nil }
      return justSet.map { anotherSpan($0, read) } ?? true
    }
  }

  /// Whether `now` is another span than `was` (its start or stop): nil, not known, is neither.
  nonisolated static func anotherSpan(_ was: SweepRange?, _ now: SweepRange?) -> Bool {
    guard let was, let now else { return false }
    return was.start != now.start || was.stop != now.stop
  }

  /// The note saying the analyzer is the signal generator is up.
  private var outputNoteShown = false

  /// The analyzer switched to the signal generator (MODE › Signal Generator): it draws no spectrum, so the window says
  /// why it holds no peaks, with a way back, for as long as it is.
  private func followOutputMode() {
    let output = traces.available && setupKeeper.state.output == true
    guard output != outputNoteShown else { return }
    outputNoteShown = output
    guard output else { return clearAdvice(.output) }
    // Back to the spectrum analyzer the analyzer takes its own defaults (marker 1 on, the waterfall off…): the rest
    // set up as recommended too.
    advise(
      .output,
      "The tinySA is in signal generator mode (MODE › Signal Generator). Peaks and the side list work in spectrum "
        + "analyzer mode.", fix: "Switch to Spectrum Analyzer", for: nil
    ) { [weak self] in self?.setUp(Preferences.setupItems.union([.analyzer]), by: .reset) }
  }

  /// The note saying the analyzer waits on its trigger is up.
  private var triggerNoteShown = false

  /// The analyzer's trigger on NORMAL or SINGLE ("ARMED" in its panel): it sweeps only when a signal crosses the trigger
  /// level, so the picture can stand still for long, and the window says why for as long as it is.
  private func followTrigger() {
    let state = setupKeeper.state
    let armed = traces.available && state.panel?.armed == true && state.output != true
    guard armed != triggerNoteShown else { return }
    triggerNoteShown = armed
    guard armed else { return clearAdvice(.trigger) }
    advise(
      .trigger,
      "The tinySA waits for its trigger (LEVEL › TRIGGER), so it sweeps only when a signal crosses the trigger level.",
      fix: "Set Trigger to Auto", for: nil
    ) { [weak self] in self?.setUp([.sweeping], by: .note) }
  }

  /// The note saying the peaks stand aside for MULTI BAND is up.
  private var multiBandNoteShown = false

  /// MULTI BAND on (FREQUENCY › MULTI BAND, "MULTI" in the panel): its labels name no start or stop, so the peaks stand
  /// aside (`PeakHold.multiBand`), and the window says why for as long as it's on. The peaks come back once it's off.
  private func followMultiBand() {
    let state = setupKeeper.state
    let on = traces.available && state.panel?.multiBand == true && state.output != true
    peakHold.multiBand = on
    guard on != multiBandNoteShown else { return }
    multiBandNoteShown = on
    guard on else { return clearAdvice(.multiBand) }
    advise(
      .multiBand, "Peak hold is off while MULTI BAND joins several bands (FREQUENCY › MULTI BAND).",
      fix: "Turn MULTI BAND Off", for: nil
    ) { [weak self] in self?.setUp([.multiBand], by: .note) }
  }

  /// Whether Max Decay is hidden as wanted now, as the window has it: the person's choice with the Max Decay button
  /// while it stands, else the rule (peaks kept for under a minute, `AnalyzerTraces.hidesDecay`), the peaks off only
  /// while Trace 1 isn't live counted as kept (they come back).
  private var decayHidden: Bool { Preferences.decayHidden(peaksOff: peaksOffForTraceOne) }

  /// What the rule goes by now, as the window has it (`Preferences.decayBasis`).
  private var decayBasis: DecayRule.Basis { Preferences.decayBasis(peaksOff: peaksOffForTraceOne) }

  /// Peaks' choice, Peak hold or Peak hold time changed whether Max Decay should be hidden: its trace hidden or shown
  /// (`applyDecayRule`), and said over the picture. Not while a set-up is under way (looked at again once it's over),
  /// nor as the tinySA's markers are chosen or go: their own commands move Max Decay between Traces 2 and 3, and put
  /// it right once they're done. A program's own traces are never put back after it: this follows the person's choices
  /// alone.
  private func followDecayRule(then: (() -> Void)? = nil) {
    guard !settingUp else {
      then?()
      return
    }
    switch decayRule.look(hidden: decayHidden, markers: Preferences.analyzerMarkers) {
    case .nothing, .noted: then?()
    case .act(_, let announce): applyDecayRule(announce: announce, then: then)
    }
  }

  /// Max Decay's trace (Trace 2, or Trace 3 while the tinySA's markers hold their peaks on Trace 2) hidden or shown as
  /// the rule has it now (`SetupKeeper.decay`), and the rule noted as acted on once it is. Only while the window is in
  /// charge of the analyzer (a tinySA Ultra over USB, no program holding it or working with it, no set-up under way),
  /// else once it is (`decayRulePending`); with that trace in Settings › Recommended Setup; and only a trace in Max
  /// Decay. `announce`: said over the picture (the person's own change), else only in the log (the markers' own
  /// commands, which say what went wrong with them). `then` once it's done.
  private func applyDecayRule(announce: Bool, then: (() -> Void)? = nil) {
    let hidden = decayHidden
    let markers = Preferences.analyzerMarkers
    let kept = traces.keptTrace()
    let n = AnalyzerTraces.decayTrace(keeping: kept)
    guard Preferences.setupItems.contains(AnalyzerSetup.Item.traces[n - 1]) else {
      decayRule.done(hidden: hidden, markers: markers)  // not the window's to set: noted as it is
      then?()
      return
    }
    // Programs' sessions too: the switch's read and its commands would cut the sweeps they read.
    guard traces.unavailableReason == nil, automation?.sessions.all.isEmpty ?? true, !settingUp else {
      decayRule.waits()
      then?()
      return
    }
    let keeper = setupKeeper!
    let why = hidden ? "peaks kept for under a minute" : "peaks not kept for under a minute"
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let done = keeper.decay(hidden: hidden, keeping: kept, for: why)
      DispatchQueue.main.async {
        guard let self else { return }
        defer { then?() }
        switch done {
        case .switched, .already, .leftAlone:
          // A trace left alone is in another mode on purpose: nothing to do until it's in Max Decay again.
          self.decayRule.done(hidden: hidden, markers: markers)
        case .failed, .superseded:
          self.decayRule.waits()
        }
        guard announce else { return }
        switch done {
        case .switched:
          self.view.flash(
            hidden
              ? "Trace \(n) is hidden while peaks are held for under a minute. To show it, click Max Decay, press "
                + "\(Shortcut.maxDecay.text), or set Peak hold time to 1 minute or more."
              : "Trace \(n) is shown again.", for: hidden ? 6 : 2.5)
        case .failed(let reason):
          let next =
            reason == SetupKeeper.screenWaits
            ? "A keypad or another screen covers the tinySA's graph. Close it, then click Reset."
            : reason + " Click Reset to try again."
          self.view.flash("Couldn't \(hidden ? "hide" : "show") Trace \(n). \(next)", for: 6)
        case .already, .leftAlone, .superseded:
          break
        }
      }
    }
  }

  /// Trace 1 stopped being live (changed at the analyzer, or by a program): the window's peaks go off, which follow
  /// it live, with a note and its fix for a while (the Trace 1 button shows it after). Live again: they come back,
  /// unless Peaks was chosen meanwhile.
  /// True when the peaks came back; `quiet`: not said here (a set-up's note says it).
  @discardableResult
  private func followTraceOne(quiet: Bool = false) -> Bool {
    // Not while the window sets the analyzer up (Trace 1 may be on its way to live): judged once it's done. Nor while
    // nothing is known (the analyzer gone): the peaks turned off for Trace 1 come back once it's found live again.
    guard !settingUp, traces.state != nil else { return false }
    let problem = traces.traceOneProblem
    defer { traceOneWasNotLive = problem != nil }
    if let problem, !traceOneWasNotLive {
      guard Preferences.peakHold else { return false }
      peaksOffForTraceOne = Preferences.peakDisplay
      Preferences.peakHold = false
      let display = peaksOffForTraceOne
      // A measurement sets Trace 1 to AVER 4 itself: it's what to turn off (Trace 1 made live with it).
      if let measurement = setupKeeper.state.panel?.measurement {
        advise(
          .traceOne,
          "MEASURE \(measurement) is running on the tinySA and set Trace 1 \(problem), so Peak hold is off.",
          fix: "Turn MEASURE Off"
        ) { [weak self] in self?.setUp([.measure, .markers], by: .reset) }
      } else {
        advise(
          .traceOne, "Trace 1 is \(problem) on the tinySA, so Peak hold is off.",
          fix: "Make Trace 1 Live"
        ) { [weak self] in
          self?.makeTraceOneLive { self?.showPeaks(display ?? Preferences.peakDisplay) }
        }
      }
    } else if problem == nil, traceOneWasNotLive, traces.state != nil {
      clearAdvice(.traceOne)
      guard let display = peaksOffForTraceOne, !Preferences.peakHold, !Preferences.analyzerMarkers else { return false }
      peaksOffForTraceOne = nil
      showPeaks(display)
      if !quiet { view.flash("Trace 1 is live again. Peak hold is back on.") }
      return true
    }
    return false
  }

  /// What the window's note with a button is about, while it's up: taken back only by what put it up.
  private enum AdviceKind { case traceOne, measurement, output, trigger, multiBand }
  private var adviceKind: AdviceKind?

  /// A note with a button that puts it right, for 20 s (the signal generator's for as long as it lasts); not over the
  /// signal generator's.
  private func advise(
    _ kind: AdviceKind, _ note: String, fix: String, for seconds: TimeInterval? = 20, _ action: @escaping () -> Void
  ) {
    if adviceKind == .output, kind != .output { return }
    adviceKind = kind
    view.advise(note, fix: fix, for: seconds, action)
  }

  private func clearAdvice(_ kind: AdviceKind) {
    guard adviceKind == kind else { return }
    adviceKind = nil
    view.advise(nil)
  }

  /// The window's peaks on, shown `display`'s way.
  private func showPeaks(_ display: PeakDisplay) {
    Preferences.defaults.set(display.rawValue, forKey: Preferences.Key.peakDisplay)
    Preferences.peakHold = true
  }

  /// Trace 1 live (on, CALC OFF, not frozen); `then` once it is.
  private func makeTraceOneLive(then: (() -> Void)?) {
    if let lock = programLock { return view.flash(lock) }
    clearAdvice(.traceOne)
    traces.send(traces.traceOneLiveCommands, then: then)
  }

  /// The window's peaks chosen while Trace 1 isn't live: asked whether to make it live first. Yes makes it live and
  /// does `then` (the peaks on); Cancel leaves Peaks as it was. False when Trace 1 is live (or not known): go ahead.
  private func askForTraceOne(then: @escaping () -> Void) -> Bool {
    guard let problem = traces.traceOneProblem else { return false }
    if let lock = programLock {
      view.flash(lock)
      return true
    }
    let alert = NSAlert()
    alert.messageText = "Peak hold needs Trace 1 live"
    alert.informativeText =
      "Trace 1 is \(problem) on the tinySA. Peak hold reads this yellow trace after each sweep. Make Trace 1 "
      + "live (on, CALC OFF) and show the peaks?"
    alert.addButton(withTitle: "Make Trace 1 Live")
    alert.addButton(withTitle: "Cancel")
    quitQuestions.showing(alert, .change("the question about Trace 1"), on: window)
    alert.beginSheetModal(for: window) { [weak self] response in
      self?.quitQuestions.answered(alert)
      guard let self, response == .alertFirstButtonReturn else { return }
      self.makeTraceOneLive(then: then)
    }
    return true
  }

  /// Who set the analyzer up: Reset, the check at launch, a program's work, a note's button that puts one thing right
  /// (Set Trigger to Auto), which keeps the held peaks.
  private enum SetUpBy {
    case reset, launch, program, note

    /// What asked for it, in the log.
    var why: String {
      switch self {
      case .reset: return "Reset"
      case .launch: return "Set Up, the check at launch"
      case .program: return "a program"
      case .note: return "a note's button"
      }
    }
  }

  /// Settings › Device's input pad chosen: the tinySA's own external gain set (LEVEL › EXT GAIN), −20 dB for a 20 dB
  /// pad, so its levels and everything read from them are at the antenna.
  func setExternalGain(_ gain: Double) {
    // No pad is −0 dB of gain: sent and logged as 0 (`ext_gain 0.0`, "0 dB").
    let gain = gain == 0 ? 0 : gain
    if let lock = programLock {
      view.flash(lock)
      return
    }
    guard traces.available else { return }
    let command = String(format: "ext_gain %.1f", gain)
    session.send([command]) { [weak self] result in
      DispatchQueue.main.async {
        guard let self else { return }
        guard case .success(let replies) = result else {
          self.view.flash("Couldn't set the tinySA's external gain. Check the USB connection and try again.")
          return
        }
        // Refused (a keypad open on the tinySA): nothing set, and the reason said.
        if let refusal = replies.first.flatMap({ AnalyzerConsole.refusal($0, to: command) }) {
          self.view.flash("Couldn't set the tinySA's external gain. " + refusal.reason)
          return
        }
        self.setupKeeper.followed([command], ours: true)
        Self.log.notice("external gain set to \(String(format: "%g", gain), privacy: .public) dB from Settings")
      }
    }
  }

  /// The title bar's Reset, View › Traces › Reset tinySA Setup, each Trace menu's: the analyzer set up as recommended
  /// (Settings › Recommended Setup), only what differs, Trace 1 unfrozen too.
  @objc func resetSetup(_ sender: Any?) {
    setUp(Preferences.setupItems, by: .reset)
  }

  /// Whether the set-up started (not while a program holds the analyzer, with no analyzer to set, or during another).
  @discardableResult
  private func setUp(_ items: Set<AnalyzerSetup.Item>, by: SetUpBy) -> Bool {
    if let lock = programLock {
      view.flash(lock)
      return false
    }
    if let reason = traces.unavailableReason {
      view.flash(reason)
      return false
    }
    guard !settingUp else { return false }
    settingUp = true
    // MEASURE off sets marker 1 on, which goes off at once: not taken for the person's own markers meanwhile (the
    // window's peaks shown all the while: not `markersOffUntil`, which holds them back).
    markersIgnoredUntil = Date().addingTimeInterval(8)
    let keeper = setupKeeper!
    let own = Preferences.analyzerMarkers
    let kept = traces.keptTrace()
    // Max Decay as the window has it now: what the rule's switch goes on from (`followDecayRule`).
    let hidden = decayHidden
    if items.contains(AnalyzerSetup.Item.traces[AnalyzerTraces.decayTrace(keeping: kept) - 1]) {
      decayRule.done(hidden: hidden, markers: Preferences.analyzerMarkers)
    }
    let session = self.session
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      // Reset unlocks the display (DISPLAY › LOCK DISPLAY): a locked one takes no touch, and nothing tells it's locked.
      if by == .reset, session.status.feeder == nil, AnalyzerSetup.pressesUnlock(firmware: session.analyzer?.firmware) {
        _ = session.console(AnalyzerSetup.unlockPress)
      }
      // Asked by the person: while the tinySA waits on its screen, it waits for that screen to close, as it did.
      let outcome = keeper.setUp(
        items, ownMarkers: own, keeping: kept, hidingDecay: hidden, fresh: true, unfreeze: true,
        putOffWhileScreenWaits: false, for: by.why)
      DispatchQueue.main.async {
        guard let self else { return }
        self.settingUpEnded()
        if by == .launch { self.launchCheckOpen = false }
        self.adoptReference()
        let back = self.followTraceOne(quiet: true)
        self.setUpDone(outcome, by: by, items: items, peaksBack: back)
      }
    }
    return true
  }

  /// What a set-up put right, said in the window; the analyzer's own markers placed again after MEASURE went off
  /// (it resets them).
  private func setUpDone(
    _ outcome: SetupKeeper.Outcome, by: SetUpBy, items: Set<AnalyzerSetup.Item> = Preferences.setupItems,
    peaksBack: Bool = false
  ) {
    if let failure = outcome.failure { return view.flash("Couldn't set up the tinySA. \(failure)") }
    if outcome.fixed.contains(where: { $0.item == .measure }), Preferences.analyzerMarkers {
      placeOwnMarkersAgain()
    }
    let fixed = outcome.fixedTitles.joined(separator: ", ")
    let left = outcome.left.map(\.now).joined(separator: ". ")
    switch by {
    case .program:
      guard !fixed.isEmpty else { return }
      view.flash("Set up for a program. \(fixed).", for: 6)
    case .note:
      // One thing put right, the held peaks kept: they came under settings it didn't change.
      if !left.isEmpty { view.flash("Couldn't set up the tinySA. \(left).", for: 6) }
    case .reset, .launch:
      // The hold starts over, the tinySA's markers' held trace too: what was held came under the settings just
      // changed (zero span, another reference level), and Reset is a fresh start.
      clearPeakHold(nil)
      // Part of the setup set (Turn MEASURE Off): what else differs, for Reset (a measurement sets the analyzer's
      // own defaults, the waterfall off and Traces 2 to 4 among them).
      let others = AnalyzerSetup.differences(
        setupKeeper.state, items: Preferences.setupItems.subtracting(items), keeping: traces.keptTrace(),
        ownMarkers: Preferences.analyzerMarkers, hidingDecay: decayHidden
      ).filter { $0.item != .trace1 }.map(\.now)  // Trace 1's said with what was set up
      let rest =
        (peaksBack ? " Peak hold is back on." : by == .reset && Preferences.peakHold ? " Peak hold cleared." : "")
        + (others.isEmpty ? "" : " \(others.joined(separator: ". ")). Click Reset to change these too.")
      if fixed.isEmpty, left.isEmpty {
        view.flash("The tinySA is set up as recommended." + rest, for: rest.isEmpty ? 2.5 : 6)
      } else if left.isEmpty {
        view.flash("Set up as recommended. \(fixed)." + rest, for: 6)
      } else {
        view.flash((fixed.isEmpty ? "" : "Changed \(fixed). ") + "Couldn't set up everything. \(left)." + rest, for: 8)
      }
    }
  }

  /// The analyzer's own markers, as the Peaks menu has them, placed again (MEASURE off reset them).
  private func placeOwnMarkersAgain() {
    guard Preferences.analyzerMarkers, let sent = markersSent, programLock == nil, status.settable else { return }
    let commands = AnalyzerMarkers.on(sent.count, holdingOn: sent.held, startingOver: false)
    heldMarkers.trackingAgain()
    sendForMarkers(commands) { [weak self] _ in self?.setupKeeper.followed(commands, ours: true) }
  }

  /// The tinySA's markers chosen and holding their peaks on Trace 3 (`AnalyzerMarkers.formerHoldTrace`), as before
  /// 1.7.0: moved to Trace 2, Max Decay to Trace 3 in place of their Max Hold (hidden under a 1-minute Peak hold time),
  /// as choosing them now does, and said in the window. Only where Trace 2 is off or in Max Decay and Trace 3 off, in
  /// Max Decay or their Max Hold: with either the person's own, the markers follow the live trace, as when they're
  /// chosen, and Trace 3 goes back off unless it's the person's. Only where the window is in charge of the analyzer
  /// (over USB, no program holding it, no feeder), and once the traces have been read: at a later find otherwise.
  /// `then` once it's done, or at once with nothing to move.
  private func moveMarkersHold(then: @escaping () -> Void) {
    let former = AnalyzerMarkers.formerHoldTrace
    guard Preferences.analyzerMarkers, Preferences.markersHeldOn == former, traces.unavailableReason == nil,
      status.feederMarkers == nil
    else { return then() }
    let request = markersRequest
    sendForMarkers(AnalyzerMarkers.holdRead) { [weak self] listed in
      guard let self, self.markersRequest == request, Preferences.analyzerMarkers,
        Preferences.markersHeldOn == former, self.traces.unavailableReason == nil,
        let replies = try? listed.get(), replies.count == AnalyzerMarkers.holdRead.count
      else { return then() }
      self.moveMarkersHold(inUse: AnalyzerMarkers.inUse(replies, held: former), request: request, then: then)
    }
  }

  private func moveMarkersHold(inUse: [Int], request: Int, then: @escaping () -> Void) {
    let former = AnalyzerMarkers.formerHoldTrace
    let count = max(Preferences.peakCount, 1)
    let hidden = decayHidden
    let (held, commands) = AnalyzerMarkers.turnOn(
      count, holding: inUse.isEmpty, inUse: inUse, before: former, hidingDecay: hidden)
    markersSent = (count, held)
    Preferences.markersHeldOn = held  // the new hold (or none) put back with them from now
    let to = held == nil ? "the live trace, Traces \(inUse) in use" : "Trace 2, Max Decay to Trace 3"
    Self.log.notice("the tinySA's markers held on Trace 3 from before 1.7.0: moved to \(to, privacy: .public)")
    sendForMarkers(commands, changesLayout: true) { [weak self] result in
      guard let self else { return then() }
      defer { then() }
      if case .failure(let error) = result {
        self.setupKeeper.mayHaveChanged()
        // Still held on Trace 3 (or not known): moved at a later find, and its restarts on Trace 3 meanwhile.
        if self.markersRequest == request, Preferences.analyzerMarkers { Preferences.markersHeldOn = former }
        self.view.flash(
          "Couldn't move the tinySA's markers to Trace 2. \(error) Click Reset, then choose tinySA Markers.")
        return
      }
      self.setupKeeper.followed(commands, ours: true)
      guard self.markersRequest == request, Preferences.analyzerMarkers else { return }
      self.heldMarkers.trackingAgain()
      self.followHeldMarkers()
      self.updatePeakHold()  // Clear Peaks for the held trace, or not
      self.applyDecayRule(announce: false)
      self.view.flash(
        held == nil
          ? Self.inUseNote(inUse)
          : "The tinySA's markers hold their peaks on Trace 2 now, in green. Max Decay moved to Trace 3.")
    }
  }

  /// The analyzer found (the app opened with it there, or it was plugged in): Trace 1 made live (and unfrozen)
  /// without asking, said in the window when it wasn't; then, the first time each launch, the check of the rest. `why`:
  /// for the log.
  private func analyzerFound(for why: String = "the tinySA found") {
    setupKeeper.mayHaveChanged()
    guard programLock == nil, !settingUp else {
      analyzerFoundWaiting = true
      return
    }
    settingUp = true
    foundSetUpOpen = true
    // The check's question may follow: markers on the screen wait for its answer (`MarkersSeen`).
    if !setupCheckedThisRun, Preferences.checkSetupAtLaunch { launchCheckOpen = true }
    let keeper = setupKeeper!
    let own = Preferences.analyzerMarkers
    let kept = traces.keptTrace()
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let outcome = keeper.setUp(
        AnalyzerSetup.Item.required, ownMarkers: own, keeping: kept, fresh: true, unfreeze: true, for: why)
      DispatchQueue.main.async {
        guard let self else { return }
        self.settingUpEnded()
        // The analyzer waits on its screen (its Version screen, say), and nothing was sent: Trace 1, then the check at
        // launch, once its graph is back.
        if outcome.putOff {
          self.setupReads.foundWasPutOff()
          if !self.setupCheckedThisRun { self.launchCheckOpen = false }
          return  // the gate stays shut until it's made, once the graph is back
        }
        // The unit as the set-up read it: the window's peaks, the markers and the hold know it without a listing.
        if let unit = keeper.state.unit.flatMap(LevelUnit.init(listed:)) { self.unitWatch.listed(unit) }
        self.adoptReference()
        if outcome.fixed.contains(where: { $0.item == .trace1 }) {
          self.view.flash("Made Trace 1 live for Peak hold.")
        }
        self.followTraceOne()
        // A hold on Trace 3 from before 1.7.0 moved first. Then Max Decay's trace as the rule has it: at the first find
        // of a launch the window hides or shows it itself, said over the picture as its switch says it, so the check
        // at launch never asks (1.8.0: it asked to hide a Trace 2 shown under a 30 s hold). At a later find, the rule
        // acted on if it waited for the tinySA. The check at launch goes by them.
        let first = !self.decaySetThisRun
        self.decaySetThisRun = true
        self.moveMarkersHold { [weak self] in
          let then: () -> Void = { [weak self] in
            self?.offerSetUp()
            self?.foundSetUpOpen = false  // its question, if any, keeps the gate shut until it's answered
          }
          if first { self?.applyDecayRule(announce: true, then: then) } else { self?.followDecayRule(then: then) }
        }
      }
    }
  }

  /// The check at launch: the first time the analyzer is found each launch (Settings' Check at launch on), what of
  /// the recommended set-up differs, and whether to set it up. Not over another question, during a recording, while a
  /// program holds the analyzer, or while a program opened the window and the person hasn't turned to it: at the next
  /// time it's found then. While its question is open, markers on the tinySA's screen don't switch Peaks to tinySA
  /// Markers (a tinySA at its defaults shows marker 1): Set Up turns them off and Peak hold carries on, and after Not
  /// Now they count as markers turned on at the tinySA do. A quit's Not Now isn't the person's: the markers wait while
  /// it quits, and the question is asked again if the quit is cancelled.
  private func offerSetUp() {
    guard !setupCheckedThisRun, Preferences.checkSetupAtLaunch, programLock == nil, window.attachedSheet == nil,
      window.isVisible, !gifs.isRecording, !Self.openedInBackground || personTurnedToWindow,
      setupKeeper.state.traces != nil  // nothing read (the analyzer didn't answer): checked at the next find
    else {
      // Not asked at this find. Once asked, the question may still be open (the tinySA plugged in again under it).
      if !setupCheckedThisRun { launchCheckOpen = false }
      return
    }
    setupCheckedThisRun = true
    // Max Decay hidden while peaks are kept for under a minute is as recommended: not offered to be shown, nor hidden
    // with a longer hold. Its trace in Max Decay shown or hidden otherwise is the window's to set, never asked.
    let kept = traces.keptTrace()
    let found = AnalyzerSetup.differences(
      setupKeeper.state, items: Preferences.setupItems, keeping: kept, ownMarkers: Preferences.analyzerMarkers,
      hidingDecay: decayHidden)
    // An attenuation set by hand to 0 dB (not the hold's own) goes on AUTO without asking: the least attenuation, so
    // AUTO can only add protection, and the hold then sets what the signals need.
    let (automatic, differences) = Self.launchCheck(
      found, checkOn: Preferences.checkSetupAtLaunch, state: setupKeeper.state, keeping: kept)
    if !automatic.isEmpty { attenuationOnAutoAtLaunch() }
    guard !differences.isEmpty else {
      launchCheckOpen = false
      return
    }
    let alert = NSAlert()
    alert.messageText = "Set up the tinySA as recommended?"
    alert.informativeText =
      differences.map { "• \($0.now)" }.joined(separator: "\n")
      + "\n\nSet Up changes these to match Settings › Recommended Setup. You can also click Reset in the toolbar at "
      + "any time."
    alert.addButton(withTitle: "Set Up")
    alert.addButton(withTitle: "Not Now")
    alert.showsSuppressionButton = true
    alert.suppressionButton?.title = "Don't ask again"
    alert.suppressionButton?.state = launchCheckTicked ? .on : .off  // as it was when a quit answered it
    let ticked = launchCheckTicked ? ", Don't ask again ticked as a quit left it" : ""
    launchCheckTicked = false
    Self.log.notice(
      "the check at launch asks\(ticked, privacy: .public): \(differences.map(\.now).joined(separator: "; "), privacy: .public)"
    )
    quitQuestions.showing(alert, .launchCheck, on: window)
    alert.beginSheetModal(for: window) { [weak self] response in
      guard let self else { return }
      self.quitQuestions.answered(alert)
      let forQuit = self.quitQuestions.answeredForQuit(alert)
      let answer = response == .alertFirstButtonReturn ? "Set Up" : "Not Now"
      let by = forQuit ? ", for a quit: the tinySA's markers wait while it quits, asked again if it's cancelled" : ""
      Self.log.notice("the check at launch answered: \(answer, privacy: .public)\(by, privacy: .public)")
      // Don't ask again is the person's answer only with their own click: a quit's leaves the check on.
      if alert.suppressionButton?.state == .on {
        if forQuit { self.launchCheckTicked = true } else { Preferences.checkSetupAtLaunch = false }
      }
      // Set Up: the markers it turns off show until it's done, so the check stays open until then.
      let started = response == .alertFirstButtonReturn && self.setUp(Preferences.setupItems, by: .launch)
      if !started, forQuit {
        self.launchCheckHeldForQuit = true  // the markers wait while the quit does
      } else if !started {
        self.launchCheckOpen = false
      }
    }
  }

  /// The check at launch's differences split: what's put right without asking (an attenuation set by hand to 0 dB,
  /// which `AnalyzerSetup.differences` lists only when it isn't the attenuation hold's own and Attenuation: Auto is
  /// checked), and what's asked about. An attenuation set by hand above 0 dB, or one not read, is never among them.
  /// Max Decay's trace (`AnalyzerTraces.decayTrace`, `kept`) shown or hidden in Max Decay, as `state` has it, is
  /// neither: the window hides or shows it as the rule has it, as the tinySA is found and as Peak hold time changes
  /// (`applyDecayRule`). That trace in another mode, or off with CALC OFF, is asked about. With the check at launch off
  /// (Don't ask again), nothing either way.
  nonisolated static func launchCheck(
    _ differences: [AnalyzerSetup.Difference], checkOn: Bool = true, state: AnalyzerSetup.State? = nil,
    keeping kept: Int? = nil
  ) -> (automatic: [AnalyzerSetup.Difference], asked: [AnalyzerSetup.Difference]) {
    guard checkOn else { return ([], []) }
    let n = AnalyzerTraces.decayTrace(keeping: kept)
    let windowsOwn: AnalyzerSetup.Item? =
      state?.traces?[n].mode == .maxDecay ? AnalyzerSetup.Item.traces[n - 1] : nil
    return (
      differences.filter { $0.item == .attenuation },
      differences.filter { $0.item != .attenuation && $0.item != windowsOwn }
    )
  }

  /// The check at launch puts an attenuation set by hand to 0 dB on AUTO, as Recommended Setup has it: `attenuate auto`
  /// between drawings, as the app's own command (the set-up follows it).
  private func attenuationOnAutoAtLaunch() {
    let keeper: SetupKeeper = setupKeeper
    let command = "attenuate auto"
    session.between([command]) { result in
      DispatchQueue.main.async {
        guard case .success(let replies) = result, let reply = replies.first,
          AnalyzerConsole.refusal(reply, to: command) == nil
        else {
          Self.log.notice("the check at launch: the attenuation set by hand to 0 dB couldn't be put on AUTO")
          return
        }
        keeper.followed([command], ours: true)
        Self.log.notice(
          "the check at launch: the attenuation set by hand to 0 dB is put on AUTO, as Recommended Setup has it")
      }
    }
  }

  /// Clear Peaks beside Peaks, while the hold is on.
  private func showClearPeaks(_ shown: Bool) { showInToolbar(.clearPeaks, shown) }

  /// Whether a tap at `x`, `y` on the analyzer's screen is on the start frequency under its graph, where the app opens
  /// Custom Span (the analyzer would open its number keypad: a first tap there picks the start, a second opens the
  /// keypad): on a tinySA Ultra's screen while its graph shows, below the graph (the waterfall too), its left side. The
  /// rest of the row stays the analyzer's (the switch between START/STOP and CENTER/SPAN, the stop), and with ⌥ held all
  /// of it is.
  private func opensCustomSpan(_ x: Int, _ y: Int) -> Bool {
    guard !NSEvent.modifierFlags.contains(.option), liveCover == .graph, status.instrument != .nanoVNA,
      let image, image.width == 480, image.height == 320
    else { return false }
    let bottom = Snapshot(image).flatMap { Graph.find(on: $0)?.bottom } ?? FrequencyRow.bottom
    return FrequencyRow.part(x: x, y: y, graphBottom: bottom) == .start
  }

  /// The hold drawn while it's on, over a spectrum (a NanoVNA's yellow trace is a measurement, not a level).
  /// The span the screen's labels showed at the last change of the peaks.
  private var spanOnScreenSeen: SweepRange?

  private func peaksChanged(_ state: PeakHold.State?, at moment: Date? = nil) {
    // The span the screen's labels show, read anew: the Band menu's checkmark follows it.
    let onScreen = state?.scale.map { SweepRange(start: $0.start, stop: $0.stop) }
    if onScreen != spanOnScreenSeen {
      spanOnScreenSeen = onScreen
      bands.spanMayHaveChanged()
      // SHIFT FREQ, told from the labels against the span swept.
      if let onScreen { setupKeeper.labelsSeen(start: onScreen.start, stop: onScreen.stop) }
    }
    let shown = Preferences.peakHold && status.instrument != .nanoVNA && !markersInTheWay ? state : nil
    // The list keeps its rows while the peaks are only held back (the hold holding on): not greyed as gone, nor added
    // again after.
    var timed = shown
    if state == nil || !markersInTheWay {
      peakList.update(shown)
      timed = peakList.log.timed(shown)  // each label at its row's time, when its signal began
    }
    // For GIFs to draw it as the window does: not while the analyzer's markers show or are going, the hold holding on,
    // nor once the hold is off (the picture that turned the analyzer's markers on, its state on its way already).
    if let moment {
      let hidden = markersInTheWay || !Preferences.peakHold
      session.recorder.notePeaks(shown == nil ? state : timed, at: moment, hidden: hidden)
    }
    livePeaks = timed
    if replay == nil { soundPeaks(timed) }
    if state == nil || !markersInTheWay { ringRows() }  // the rows' peaks as the list has them now
  }

  /// The live picture's peaks shown with their sounds: on the live screen with Peak sounds on, a new label's wash, and
  /// its new row's, waits for its enter sound (`PeakSounds`), and lights with it, and a label leaving stays at full
  /// until its leave sound, and fades with it. A row lights with its label only when
  /// it's that label's alone, new with it. Every other new row lights at once, and the side list never sounds.
  private func soundPeaks(_ timed: PeakHold.State?) {
    let sounds = PeakSounds.shared
    if sounds.washes == nil {
      sounds.washes = { [weak self] id, shape in
        guard let self else { return }
        self.view.startWash(id, shape ?? PeakOverlay.gifWash)
        self.peakList.release(id, wash: shape)  // a sonar sound's timing, or the usual one
      }
      sounds.leftOut = { [weak self] id in self?.peakList.release(id) }
      sounds.fades = { [weak self] id, shape in self?.view.startFade(id, shape) }
      sounds.unleft = { [weak self] id in self?.view.dropGhost(id) }
    }
    let waits = sounds.timesWashes
    let leavesWait = sounds.timesFades
    let changes = view.showPeaks(timed, waits: waits, leavesWait: leavesWait)
    if !leavesWait { view.fadeWaiting() }
    if !waits { view.lightWaiting() }
    if waits {
      let numbers = Dictionary(changes.ids.map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
      for id in changes.entered {
        guard let number = numbers[id], let row = peakList.log.row(forLabel: number), row.number == number,
          row.sharedBy.isEmpty
        else { continue }
        peakList.hold(row.id, for: id)
      }
    } else {
      peakList.releaseAll()
    }
    sounds.live(changes, in: view)
  }

  /// The list's row the pointer is over, by its id.
  private var hoveredRow: Int?

  private var highlightWatch: AnyCancellable?

  /// Whether the toolbar offers its own menu of display modes: "n/a" before macOS 15, which has no switch for it.
  private static func displayMenuOffered(_ toolbar: NSToolbar) -> String {
    if #available(macOS 15.0, *) { return "\(toolbar.allowsDisplayModeCustomization)" }
    return "n/a"
  }

  /// The list's highlighted rows' peaks and the hovered row's ringed where the picture has them: each by its number
  /// near where the list has it now (the list follows a held peak as it drifts), so not another peak given the
  /// number later; none for a row no longer held, unless a replay shows it then. `highlighted`: the highlighted rows
  /// as they're about to be (the list tells of a change before it has it).
  private func ringRows(highlighted: [Int]? = nil) {
    let wanted = highlighted ?? peakList.highlighted
    let markers = peakList.source == .markers
    let rings = Self.rings(
      highlighted: wanted, hovered: hoveredRow, entries: peakList.log.entries, markers: markers,
      replaying: replay != nil)
    if view.highlightedPeaks != rings { view.highlightedPeaks = rings }
    // The markers' rows: each ringed at its marker's point on the picture, as the tinySA draws it.
    var spots = markers ? markerSpots(highlighted: wanted) : []
    #if DEBUG
      if let shown = showcaseMarkerSpots() { spots = shown }
    #endif
    if view.highlightedSpots != spots { view.highlightedSpots = spots }
  }

  #if DEBUG
    /// The showcase's markers' rings (TINYSA_SCREEN_SHOWCASE_MARKERS=3): the first so many markers the picture
    /// shows, as rows of theirs highlighted would ring them. The showcase has no tinySA to list its markers.
    private func showcaseMarkerSpots() -> [MarkerSpots.Spot]? {
      guard let count = Showcase.markersAsked, let screen = image.flatMap(Snapshot.init),
        let graph = Graph.find(on: screen), let pickup = DragPickup(screen: screen)
      else { return nil }
      let listed = pickup.markers.prefix(count).enumerated().map {
        DragPickup.Listed(number: $0 + 1, index: $1.x - graph.left)
      }
      return MarkerSpots.find(
        on: screen, markers: listed, points: screen.width - graph.left, on: AnalyzerMarkers.count)
    }
  #endif

  /// Whether a row of the tinySA's markers is highlighted or under the pointer, so its ring follows the picture.
  private var markerRowsWanted: Bool {
    peakList.source == .markers && (hoveredRow != nil || !peakList.highlighted.isEmpty)
  }

  /// Where the markers of the list's highlighted rows and of the hovered one are on the picture as it is now
  /// (`MarkerSpots`): none while a replay shows, or a keypad or a menu is over the graph.
  private func markerSpots(highlighted: [Int]) -> [MarkerSpots.Spot] {
    guard replay == nil, liveCover == .graph else { return [] }
    let placed = heldMarkers.placedMarkers
    let span = setupKeeper.state.span ?? placed?.span
    let wanted = Self.markerPoints(
      highlighted: highlighted, hovered: hoveredRow, entries: peakList.markerLog.entries, placed: placed?.markers,
      span: span)
    guard !wanted.isEmpty, let screen = image.flatMap(Snapshot.init) else { return [] }
    return MarkerSpots.find(on: screen, markers: wanted, points: span?.points, on: placed?.markers.count)
  }

  /// The markers of the list's rows that are wanted (highlighted, or under the pointer) and still on the tinySA,
  /// each with its sweep point: as the app placed it (`placed`), else where its frequency is in `span`. One marker
  /// once, however many rows name it.
  nonisolated static func markerPoints(
    highlighted: [Int], hovered: Int?, entries: [PeakLog.Entry], placed: [DragPickup.Listed]?, span: SweepRange?
  ) -> [DragPickup.Listed] {
    var wanted = Set(highlighted)
    if let hovered { wanted.insert(hovered) }
    var points: [DragPickup.Listed] = []
    for entry in entries where wanted.contains(entry.id) && entry.held {
      guard !points.contains(where: { $0.number == entry.number }) else { continue }
      if let known = placed?.first(where: { $0.number == entry.number }) {
        points.append(known)
      } else if let span, let count = span.points,
        let index = MarkerSpots.point(of: entry.frequency, start: span.start, stop: span.stop, points: count)
      {
        points.append(DragPickup.Listed(number: entry.number, index: index))
      }
    }
    return points
  }

  /// The rings for the list's rows: one for each highlighted row and for the hovered one (once, when it's one of the
  /// highlighted), in the rows' order, for those whose peaks are held now, or any while a replay shows.
  nonisolated static func rings(
    highlighted: [Int], hovered: Int?, entries: [PeakLog.Entry], markers: Bool, replaying: Bool
  ) -> [PeakOverlay.Ring] {
    // The markers' rows have rings of their own, at the markers' points (`markerSpots`).
    guard !markers else { return [] }
    var wanted = Set(highlighted)
    if let hovered { wanted.insert(hovered) }
    // Nothing highlighted or hovered, as most sweeps: no row looked at. Every row was, on every sweep (1.8.0).
    guard !wanted.isEmpty else { return [] }
    // A row can carry more than one label (a signal's two tips, `sharedBy`): each is ringed. Those numbers are held now,
    // so each is that label alone, wherever on the signal it stands.
    return entries.filter { wanted.contains($0.id) && ($0.held || replaying) }
      .flatMap { entry in
        [PeakOverlay.Ring(number: entry.number, column: entry.column)]
          + (entry.held ? entry.sharedBy.map { PeakOverlay.Ring(number: $0, column: nil) } : [])
      }
  }

  /// The analyzer's markers on the latest picture, or asked off and not known off yet (a feeder that follows the
  /// window's choice turns them off within a second or two): the app's peaks wait, so the two never show together.
  /// Not for long with none on the screen (a word late or lost), the same bound as for counting markers.
  private var markersInTheWay: Bool {
    MarkersWait(
      markersChosen: Preferences.analyzerMarkers, markersShown: markersOnScreen, fed: status.feeder != nil,
      feederSays: status.feederMarkers, offUntil: markersOffUntil, goneBy: markersGoneBy
    ).peaksWait(now: Date())
  }

  /// Until when the app's peaks wait for the analyzer's markers asked off (nil once they're known off).
  private var markersOffUntil: Date?
  /// Until when markers on the screen come from the window's own set-up (MEASURE off turns marker 1 on, then off), not
  /// counted as the person's.
  private var markersIgnoredUntil: Date?

  @objc func toggleFloatOnTop(_ sender: Any?) {
    Preferences.floatOnTop.toggle()
    updateWindowLevel()
  }

  /// Float on Top keeps the window above other apps' windows while another app is in front (a call's, say); while this
  /// app is, its own windows (Settings, About, sheets) open above it as usual.
  @objc private func updateWindowLevel() {
    window.level = Preferences.floatOnTop && !NSApp.isActive ? .floating : .normal
  }

  // MARK: Menu actions

  /// What a screenshot saves or copies: the analyzer's screen, with the peak hold over it as the window shows it while
  /// it's on (at twice the screen's size then, so its words can be read), unless Settings leaves it out.
  /// Light or dark as Settings › GIFs › Theme has it, as the window is unless another is chosen.
  private func screenshot() -> CGImage? {
    guard let image else { return nil }
    let theme = Preferences.pictureTheme()
    guard Preferences.screenshotPeaks, Preferences.peakHold, status.instrument != .nanoVNA, !markersInTheWay,
      let state = peakHold.state, let screen = Snapshot(image)
    else {
      guard theme == .light, let screen = Snapshot(image) else { return image }
      var options = GIFOptions(showsDate: false, showsTime: false)
      options.theme = .light
      return GIF.still(screen, at: Date(), options: options).image() ?? image
    }
    var options = GIFOptions(
      scale: 2, showsDate: false, showsTime: false, peaks: Preferences.peakLook(in: theme))
    options.theme = theme
    // With the room above the picture the window's labels take now.
    return GIF.still(screen, caption: Caption(clock: Date()), options: options, peaks: state, above: view.labelsAbove)
      .image() ?? image
  }

  @objc func saveScreenshot(_ sender: Any?) {
    guard let image = screenshot() else { return }
    tookScreenshot()
    do {
      // Named after when its picture came (not now: the picture may have stopped coming), never over another file.
      let start = session.recorder.latestSnapshot()?.time ?? Date()
      let saved = try Preferences.saveFolder.save(for: start, extension: "png") { url in
        guard
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
      }
      if let moved = saved.moved { Preferences.saveFolder = moved }
      view.flash(saved.note())
    } catch {
      view.flash("Couldn't save the screenshot. \(error.localizedDescription)")
    }
  }

  /// ⌘C copies what's selected: the side list's highlighted rows while there are some, as its own Copy does (the
  /// same text, the rows flashing, the highlight gone), else a screenshot. The picture says which.
  @objc func copy(_ sender: Any?) {
    let rows = highlightedRows
    if !rows.isEmpty {
      peakList.copy(peakList.text(rows, header: false), rows: rows)
      view.flash(Self.copiedNote(rows: rows.count))
      return
    }
    guard let image = screenshot() else { return }
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.writeObjects([NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))])
    tookScreenshot()
    view.flash("Screenshot copied.")
  }

  /// The side list's highlighted rows, in the order it shows them: what ⌘C copies. None while the list is hidden.
  private var highlightedRows: [PeakLog.Entry] {
    guard listShown, !peakList.highlighted.isEmpty else { return [] }
    return peakList.rows.filter { peakList.highlighted.contains($0.id) }
  }

  /// Edit › Copy's title: what ⌘C would copy now.
  nonisolated static func copyTitle(highlighted rows: Int) -> String {
    rows == 0 ? "Copy Screenshot" : rows == 1 ? "Copy 1 Row" : "Copy \(rows) Rows"
  }

  /// What the picture says once rows are copied.
  nonisolated static func copiedNote(rows: Int) -> String { rows == 1 ? "1 row copied." : "\(rows) rows copied." }

  /// File › Stop & Copy Recording's title: while recording it stops, saves and copies, else it copies the last
  /// recording.
  nonisolated static func copyRecordingTitle(recording: Bool) -> String {
    recording ? "Stop & Copy Recording" : "Copy Last Recording"
  }

  /// A screenshot taken (⌘S, ⌘C): the Mac's shutter sound and a flash over the picture, as a camera does.
  private func tookScreenshot() {
    Shutter.play()
    view.flashShutter()
  }

  @objc func actualSize(_ sender: Any?) { setScale(1) }
  @objc func doubleSize(_ sender: Any?) { setScale(2) }
  @objc func tripleSize(_ sender: Any?) { setScale(3) }

  /// The window at a whole number of the analyzer's pixels to each of its points, as far as the screen allows.
  private func setScale(_ scale: CGFloat) {
    guard !window.styleMask.contains(.fullScreen) else { return }
    let pixels = pictureSize
    var picture = CGSize(width: pixels.width * scale, height: pixels.height * scale)
    // At least as wide as the title bar's items need (the window's narrowest): the picture its size all the same, the
    // bands either side of it.
    let least = window.contentMinSize.width
    let bar = window.barOverContent
    var frame = window.frameRect(
      forContentRect: NSRect(
        origin: .zero, size: CGSize(width: max(picture.width + besidePicture, least), height: picture.height + bar)))
    if let visible = window.screen?.visibleFrame, frame.width > visible.width || frame.height > visible.height {
      let chrome = window.chrome
      let fit = min(
        (visible.width - chrome.width - besidePicture) / picture.width, (visible.height - chrome.height) / picture.height)
      picture = CGSize(width: picture.width * fit, height: picture.height * fit)
      frame = window.frameRect(
        forContentRect: NSRect(
          origin: .zero, size: CGSize(width: picture.width + besidePicture, height: picture.height + bar)))
    }
    frame.origin = CGPoint(x: window.frame.midX - frame.width / 2, y: window.frame.maxY - frame.height)
    window.setFrame(window.constrainFrameRect(frame, to: window.screen), display: true, animate: true)
  }

  @objc func toggleControl(_ sender: Any?) {
    Preferences.controlEnabled.toggle()
  }

  /// Escape (the key, or View › Back to the tinySA's Main Screen): the pointer or the pen ends when one is on, else the
  /// analyzer goes back to its graph by its own touches (`EscapeRun`): a number being typed cancelled, a menu closed.
  @objc func escape(_ sender: Any?) {
    // Rows highlighted in the side list: the highlight goes, and nothing else.
    if !peakList.highlighted.isEmpty {
      peakList.highlighted = []
      return
    }
    typing.drop()  // what was typed for a keypad goes, and the keypad is cancelled below
    if let replay {
      replay.stop()
      return
    }
    if view.tool != .none {
      setTool(.none)
      return
    }
    if let lock = programLock { return view.flash(lock) }
    guard Preferences.controlEnabled else {
      view.flash("Escape needs clicks turned on. Turn on View › Send Clicks to the tinySA.")
      return
    }
    guard status.controllable else {
      if status.note == nil { untappable() }  // otherwise the note over the picture says why
      return
    }
    stopEscape()
    escapeRun = EscapeRun(session: session, current: image.flatMap { Snapshot($0) }) { [weak self] message in
      self?.escapeRun = nil
      if let message { self?.view.flash(message) }
    }
  }

  private func stopEscape() {
    escapeRun?.stop()
    escapeRun = nil
    typing.cancelEnded()  // a cancel of the keypad's, stopped
  }

  /// The number keypad cancelled with its erase key, tapped until it closes (Escape's way, the keypad alone): ⌫ with a
  /// blank line drawn over characters of the tinySA's.
  private func cancelKeypad() {
    escapeRun?.stop()
    guard status.controllable else { return typing.cancelEnded() }
    escapeRun = EscapeRun(session: session, current: image.flatMap { Snapshot($0) }, keypadOnly: true) {
      [weak self] message in
      self?.escapeRun = nil
      self?.typing.cancelEnded()
      if let message { self?.view.flash(message) }
    }
  }

  // MARK: Typing on the tinySA's keypad

  /// Keys typed in the window while the picture shows the tinySA's number keypad go to it (`KeypadTyping`), before the
  /// menus' (⌫ is Replay's elsewhere) and whatever view has the focus (the peak list's).
  private func setUpTyping() {
    typing.refusal = { [weak self] in self?.typingRefusal() }
    typing.send = { [weak self] value in
      guard let self else { return }
      self.stopEscape()
      let went = self.session.enter(value) { [weak self] went in
        DispatchQueue.main.async { MainActor.assumeIsolated { self?.typedValueSent(went) } }
      }
      if went { self.checkTyping(after: KeypadTyping.writeWithin) } else { self.typedValueSent(false) }
    }
    typing.withdraw = { [weak self] in self?.session.withdrawTyped() }
    typing.cancel = { [weak self] in self?.cancelKeypad() }
    typing.tapErase = { [weak self] in
      guard let self, let screen = self.image.flatMap(Snapshot.init),
        let touch = ScreenState.numberKeypad.escapeTouch(on: screen)
      else { return }
      self.stopEscape()
      self.session.touch(x: touch.x, y: touch.y)
      self.session.release(x: touch.x, y: touch.y)
    }
    typing.flash = { [weak self] note in self?.view.flash(note, for: 4) }
    typing.show = { [weak self] line in
      guard let self else { return }
      self.view.showTyped(line, text: self.typing.typedText)
    }
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, event.window === self.window, self.keypadKey(event) else { return event }
      return nil
    }
    // ⌘⌫ and ⌥W in a text field of any of the app's windows edit its text, not Clear Peaks or Waterfall; and the main
    // window's keys in another window are that window's.
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      if Self.giveToText(event, in: event.window?.firstResponder) { return nil }
      guard let self else { return event }
      return Self.giveToWindow(event, in: event.window, main: self.window) ? nil : event
    }
  }

  /// The session's answer for a value typed for the tinySA's keypad: typed on its console, and the keypad looked at
  /// `closeWithin` later, or not sent.
  private func typedValueSent(_ went: Bool) {
    typing.sent(went)
    typingTimer?.invalidate()
    guard went, typing.writtenAt != nil else { return }
    checkTyping(after: KeypadTyping.closeWithin)
  }

  /// The value typed for the keypad looked at again (`KeypadTyping.check`) `seconds` from now.
  private func checkTyping(after seconds: TimeInterval) {
    typingTimer?.invalidate()
    let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.typing.check() }
    }
    RunLoop.main.add(timer, forMode: .common)
    typingTimer = timer
  }

  /// A key typed in the window, taken by the tinySA's number keypad (true) or left to the window: only while the live
  /// picture shows one, no sheet is open and no text field is being edited.
  private func keypadKey(_ event: NSEvent) -> Bool {
    guard window.attachedSheet == nil, replay == nil, status.instrument != .nanoVNA, !(window.firstResponder is NSText),
      let key = KeypadTyping.key(characters: event.characters, keyCode: event.keyCode, modifiers: event.modifierFlags)
    else { return false }
    // Clicks on their way to the tinySA (a keypad they open not shown yet, or held up behind other work): the key
    // waits for them and their picture, in order, rather than being lost (bench, 2026-12-15: M and Return typed while
    // the clicks that opened CENTER waited were dropped).
    if heldKeys.typed(
      key, keypadShown: liveCover == .numberKeypad, clicksOnTheirWay: session.clicksOnTheirWay(),
      repeated: event.isARepeat)
    {
      Self.typingLog.notice("a key typed while clicks were on their way: held for the keypad (\(self.heldKeys.keys.count))")
      lookAtHeldKeys()
      return true
    }
    guard liveCover == .numberKeypad else { return false }
    return typing.key(key, on: image.flatMap(Snapshot.init), cover: liveCover, repeated: event.isARepeat)
  }

  /// Keys typed while clicks were on their way to the tinySA (`keypadKey`), for the keypad they open.
  private var heldKeys = HeldKeys()
  private var heldKeysTimer: Timer?

  /// The held keys looked at again from the latest picture every fifth of a second while any are held, not only as a
  /// picture comes: once a keypad is drawn the tinySA's screen stops changing and sends no picture, so keys held for it
  /// waited on (bench, build 924, 2026-12-15).
  private func lookAtHeldKeys() {
    guard heldKeysTimer == nil else { return }
    let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        if !self.heldKeys.keys.isEmpty, let latest = self.session.recorder.latestSnapshot()?.snapshot {
          self.heldKeysPicture(latest, cover: ScreenState.of(latest))
        }
        if self.heldKeys.keys.isEmpty {
          self.heldKeysTimer?.invalidate()
          self.heldKeysTimer = nil
        }
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    heldKeysTimer = timer
  }

  /// A picture with keys held (`HeldKeys`): typed on the keypad once it shows with every click before them taken,
  /// said and dropped when the clicks went a while ago and no keypad came.
  private func heldKeysPicture(_ snapshot: Snapshot, cover: ScreenState) {
    guard !heldKeys.keys.isEmpty else { return }
    guard replay == nil else { return heldKeys.clear() }
    let next = heldKeys.picture(
      keypadShown: cover == .numberKeypad,
      clicksShown: !session.clicksOnTheirWay(recently: KeypadTyping.clicksShown),
      clicksLongGone: !session.clicksOnTheirWay(recently: KeypadTyping.noKeypadAfter))
    switch next {
    case .wait:
      break
    case .type(let keys):
      Self.typingLog.notice("\(keys.count) keys held for the keypad: typed now")
      for key in keys { _ = typing.key(key, on: snapshot, cover: cover) }
    case .drop(let count):
      Self.typingLog.notice("\(count) keys held for a keypad that didn't open: dropped, said")
      view.flash("The keys typed weren't sent, as no keypad opened on the tinySA. Open one and type again.")
    }
  }

  /// A press on the picture while it shows the tinySA's number keypad, taken by it (true: nothing of it goes to the
  /// tinySA) or left to go on as a touch. A program holding the tinySA leaves it to the tap's own refusal.
  private func keypadClick(_ x: Int, _ y: Int) -> Bool {
    guard programLock == nil, liveCover == .numberKeypad, status.instrument != .nanoVNA else { return false }
    return typing.click(x: x, y: y, on: image.flatMap(Snapshot.init), cover: liveCover)
  }

  /// Why a value typed for the tinySA's keypad can't reach it now, said on the keypad's first key; nil when it can.
  private func typingRefusal() -> String? {
    if let lock = programLock { return lock }
    guard Preferences.controlEnabled else {
      return "Typing on the keypad needs clicks turned on. Turn on View › Send Clicks to the tinySA."
    }
    guard status.feeder == nil, status.controllable, status.instrument == .tinySA else {
      return "Typing a value needs the tinySA on USB. Click the keypad's keys."
    }
    guard NumberKeypad.takesTypedValues(firmware: typingFirmware ?? session.analyzer?.firmware) else {
      return "Typing a value needs tinySA firmware v1.4-109 or later. Update the firmware, or click the keypad's keys."
    }
    return nil
  }

  @objc func openRepository(_ sender: Any?) {
    NSWorkspace.shared.open(Self.repository)
  }

  #if !STORE_EDITION
    @objc func openIntegrationGuide(_ sender: Any?) {
      NSWorkspace.shared.open(Self.repository.appendingPathComponent("blob/main/docs/INTEGRATION.md"))
    }
  #endif

  /// The About box (`AboutWindow`), over the main window's screen.
  @objc func showAbout(_ sender: Any?) {
    AboutWindow.shared.show(over: window.screen)
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(saveScreenshot(_:)):
      item.title = "Save Screenshot to \(Preferences.saveFolderName)"
      return image != nil && window.attachedSheet == nil && !gifs.isEditorKey  // ⌘S in the editor saves its GIF
    case #selector(copy(_:)):
      // ⌘C in the editor copies its frame. Here it copies what's selected, and the item says what.
      let rows = highlightedRows.count
      item.title = Self.copyTitle(highlighted: rows)
      return (rows > 0 || image != nil) && window.attachedSheet == nil && !gifs.isEditorKey
    case #selector(toggleControl(_:)):
      item.state = Preferences.controlEnabled ? .on : .off
      return true
    case #selector(togglePointer(_:)):
      item.state = view.tool == .pointer ? .on : .off
      return true
    case #selector(escape(_:)):
      return window.isKeyWindow && window.attachedSheet == nil  // elsewhere Escape does what it does there
    case #selector(toggleReplay(_:)):
      item.title = replay == nil ? "Replay" : "Stop Replay"
      return window.isKeyWindow && window.attachedSheet == nil  // elsewhere ⌫ deletes
    #if !STORE_EDITION
      case #selector(takeBack(_:)):
        let holder = automation?.sessions.holder
        if let holder, let wanted = holder.wanted, Date().timeIntervalSince(wanted) >= 60 {
          item.title = "End \(holder.name)'s Hold…"
        } else {
          item.title = "Take the tinySA Back…"
        }
        return holder != nil && window.attachedSheet == nil
      case #selector(toggleKeep(_:)):
        item.state = automation?.sessions.keptByPerson == true ? .on : .off
        return true
    #endif
    case #selector(togglePen(_:)):
      item.state = view.tool == .pen ? .on : .off
      return true
    case #selector(togglePeakHold(_:)):
      item.state = Preferences.peakHold ? .on : .off
      return status.instrument != .nanoVNA
    case #selector(choosePeaks(_:)):
      let shown =
        Preferences.analyzerMarkers
        ? Self.ownMarkers
        : Preferences.peakHold ? PeakDisplay.allCases.firstIndex(of: Preferences.peakDisplay) ?? -1 : -1
      item.state = item.tag == shown ? .on : .off
      if item.tag == Self.ownMarkers { item.toolTip = ownMarkersAvailable ? ownMarkersTip : ownMarkersUnavailable }
      if keyIsForTyping { return false }  // its ⌥ key types a character there
      return status.instrument != .nanoVNA && (item.tag != Self.ownMarkers || ownMarkersAvailable)
    case #selector(toggleSideList(_:)):
      item.state = Preferences.sideList ? .on : .off
      return true
    case #selector(togglePeakSounds(_:)):
      item.state = Preferences.peakSounds ? .on : .off
      return true
    case #selector(togglePausePeaks(_:)):
      item.title = peakHold.paused ? "Resume Peaks" : "Pause Peaks"
      if keyIsForTyping { return false }  // ⌥P types π there
      return Preferences.peakHold && !Preferences.analyzerMarkers
    case #selector(showCustomLabels(_:)):
      return !keyIsForTyping
    case #selector(checkForSpurs(_:)):
      return status.instrument == .tinySA && status.settable && status.feeder == nil && !spurCheck.running && !spurReading
    case #selector(largerListText(_:)):
      return window.isKeyWindow && window.attachedSheet == nil && Preferences.sideListTextSize.larger != nil
    case #selector(smallerListText(_:)):
      return window.isKeyWindow && window.attachedSheet == nil && Preferences.sideListTextSize.smaller != nil
    case #selector(toggleMaxDecay(_:)):
      let decay = traces.decay
      item.state = decay.on ? .on : .off
      return decay.enabled && window.isKeyWindow && window.attachedSheet == nil  // elsewhere ⌘D is that window's
    case #selector(clearPeakHold(_:)):
      if keyIsForTyping || !window.isKeyWindow || window.attachedSheet != nil { return false }  // ⌘⌫ deletes there
      // The window's hold, or the analyzer's held trace under its markers.
      return (Preferences.peakHold || (Preferences.analyzerMarkers && Preferences.markersHoldTrace))
        && status.instrument != .nanoVNA
    case #selector(setPeakWindow(_:)):
      item.state = Preferences.defaults.integer(forKey: Preferences.Key.peakWindow) == item.tag ? .on : .off
      return status.instrument != .nanoVNA
    case #selector(toggleFloatOnTop(_:)):
      item.state = Preferences.floatOnTop ? .on : .off
      return true
    case #selector(toggleRecording(_:)):
      item.title = gifs.isRecording ? "Stop Recording" : "Record GIF"
      return gifs.canRecord
    case #selector(stopAndSaveRecording(_:)):
      item.title = gifs.isRecording ? "Stop & Save Recording" : "Record GIF"
      return gifs.canRecord
    case #selector(stopAndCopyRecording(_:)):
      // ⌥⌘C in the editor copies its GIF. Here it's the recording: the one running, or the last one made.
      item.title = Self.copyRecordingTitle(recording: gifs.isRecording)
      if gifs.isEditorKey { return false }
      if gifs.isRecording { return true }
      if case .link = lastGIFState.shown { return true }
      return false
    case #selector(toggleWaterfall(_:)):
      item.state = waterfallButton.state
      if keyIsForTyping || !window.isKeyWindow || window.attachedSheet != nil { return false }  // ⌥W types ∑ there
      return waterfallButton.isEnabled
    case #selector(actualSize(_:)), #selector(doubleSize(_:)), #selector(tripleSize(_:)):
      return !window.styleMask.contains(.fullScreen)
    case #selector(openLastGIF(_:)):
      if case .link = lastGIFState.shown { return true }
      return false  // none yet, or the one before while a GIF is being written
    default:
      return true
    }
  }
}

extension NSWindow {
  /// The height of the title bar where the window's content runs under it (macOS 26's look), where the picture can't
  /// go: none where the content starts below the title bar.
  var barOverContent: CGFloat {
    guard styleMask.contains(.fullSizeContentView), !styleMask.contains(.fullScreen) else { return 0 }
    return max(0, frame.height - contentLayoutRect.height)
  }

  /// The window's size that isn't the picture's or the list's: its frame around the content, and the title bar where
  /// the content runs under it.
  var chrome: NSSize {
    let around = frameRect(forContentRect: .zero).size
    return NSSize(width: around.width, height: around.height + barOverContent)
  }
}

extension NSToolbarItem.Identifier {
  static let pointer = NSToolbarItem.Identifier("pointer")
  static let pen = NSToolbarItem.Identifier("pen")
  /// The analyzer's waterfall on or off.
  static let waterfall = NSToolbarItem.Identifier("waterfall")
  /// The analyzer's Max Decay trace shown or hidden.
  static let maxDecay = NSToolbarItem.Identifier("maxDecay")
  static let traces = NSToolbarItem.Identifier("traces")
  static let reset = NSToolbarItem.Identifier("reset")
  static let replay = NSToolbarItem.Identifier("replay")
  static let peaks = NSToolbarItem.Identifier("peaks")
  static let band = NSToolbarItem.Identifier("band")
  static let record = NSToolbarItem.Identifier("record")
  static let lastGIF = NSToolbarItem.Identifier("lastGIF")
  /// Clear Peaks, beside Peaks while the hold is on.
  static let clearPeaks = NSToolbarItem.Identifier("clearPeaks")
  /// Peak Sounds on or off, a speaker beside Peaks.
  static let peakSounds = NSToolbarItem.Identifier("peakSounds")
  static let sideList = NSToolbarItem.Identifier("sideList")
  /// The window's title, the first item (`WindowTitleView`).
  static let windowTitle = NSToolbarItem.Identifier("windowTitle")
}

/// The analyzer's waterfall asked on or off with its button, until a picture shows it so: each press of its own menu
/// item (DISPLAY › WATERFALL) the next size, off after the biggest. Only a picture drawn after the last press, once
/// it's done, says where the waterfall is: one from before it (a second click while a press is under way) would end
/// the asking early, and the press would then undo it. Four presses and ten seconds at most for each asking.
struct WaterfallAsking: Equatable {
  enum Next: Equatable { case wait, press, done, giveUp }

  /// On or off, as asked last.
  private(set) var on: Bool
  private var since: Date
  private var presses = 0
  private var pressedAt: Date?
  private var pressing = false

  init(on: Bool, at moment: Date) {
    self.on = on
    since = moment
  }

  /// Clicked again before a picture showed the first: the other way, the presses counted afresh.
  mutating func clickedAgain(at moment: Date) {
    on.toggle()
    since = moment
    presses = 0
  }

  mutating func pressSent() {
    presses += 1
    pressing = true
  }

  mutating func pressDone(at moment: Date) {
    pressing = false
    pressedAt = moment
  }

  /// What a picture showing `seen`, drawn at `time`, calls for at `now`.
  func next(seen: Waterfall?, at time: Date, now: Date) -> Next {
    guard !pressing, let seen, let pressedAt, time > pressedAt.addingTimeInterval(0.3) else { return .wait }
    if (seen != .off) == on { return .done }
    return presses >= 4 || now.timeIntervalSince(since) >= 10 ? .giveUp : .press
  }
}

/// What the toolbar's link to the last GIF shows: nothing before the first GIF, the words of a GIF in the making
/// ("Saving…", "Copying…") while one is (a link then would open the GIF before it), and once every GIF in the making is
/// written, the link to the latest; one that failed leaves it as it was.
struct LastGIFState: Equatable {
  enum Shown: Equatable {
    case none
    case busy(String)
    case link(URL)
  }

  private(set) var last: URL?
  private var making: String?
  private var madeMeanwhile = false

  var shown: Shown { making.map(Shown.busy) ?? last.map(Shown.link) ?? .none }

  /// A GIF began to be made (`what`), or none is in the making any more (nil). Whether the link pulses now: one was
  /// written meanwhile.
  mutating func making(_ what: String?) -> Bool {
    if let what {
      making = what
      return false
    }
    guard making != nil else { return false }
    making = nil
    defer { madeMeanwhile = false }
    return madeMeanwhile
  }

  /// A GIF written: the link's from now, or once the rest in the making are written too. Whether it pulses now.
  mutating func made(_ url: URL) -> Bool {
    last = url
    guard making == nil else {
      madeMeanwhile = true
      return false
    }
    return true
  }
}

/// Opening the last recording from its link, its menu item or its shortcut, one open at a time. The app that plays it
/// may take seconds to start (a browser that wasn't running), and nothing showed meanwhile: eight presses opened it
/// eight times. Now a press shows at once (`changed`: the link says Opening…), and further presses for the same
/// recording do nothing until its open is done, or `patience` seconds have gone with no word of it.
@MainActor
final class LastRecordingOpener {
  /// How long an open may take before the link is a link again.
  static let patience: TimeInterval = 10

  /// Opens a recording where it plays and says when that's done, with the error if it failed. Tests give a slow one.
  var open: (URL, @escaping (Error?) -> Void) -> Void = { LastRecordingOpener.openWhereItPlays($0, done: $1) }
  var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
  /// Calls back after some seconds, on the main thread. Tests call it themselves.
  var after: (TimeInterval, @escaping () -> Void) -> Void = { seconds, then in
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated(then) }
  }
  /// Told as an open begins or ends, for the link to show it, and of an open that failed.
  var changed: () -> Void = {}
  var failed: (URL, Error) -> Void = { _, _ in }

  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "clicks")

  /// The open under way: which recording, since when, and its number (a later open of the same file is another).
  private var under: (url: URL, since: TimeInterval, number: Int)?
  private var opens = 0

  /// The recording being opened now, if any.
  var opening: URL? { under?.url }

  /// A press for `url`: opened, unless its open is under way already. Whether it opened it.
  @discardableResult
  func press(_ url: URL) -> Bool {
    let now = uptime()
    if let under, under.url == url, now - under.since < Self.patience {
      Self.log.notice(
        "Last recording pressed again \(Int(((now - under.since) * 1000).rounded()), privacy: .public) ms into its open: nothing more done")
      return false
    }
    opens += 1
    let number = opens
    under = (url, now, number)
    Self.log.notice("Last recording pressed: opening \(url.lastPathComponent, privacy: .public)")
    changed()
    open(url) { [weak self] error in
      // Wherever the opener answers: back on the main thread.
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.done(number, error) } }
    }
    after(Self.patience) { [weak self] in self?.givenUp(number) }
    return true
  }

  /// An open answered: the link is a link again.
  private func done(_ number: Int, _ error: Error?) {
    guard let under, under.number == number else { return }
    let took = Int(((uptime() - under.since) * 1000).rounded())
    if let error {
      Self.log.notice(
        "Last recording: couldn't open after \(took, privacy: .public) ms: \(error.localizedDescription, privacy: .public)")
    } else {
      Self.log.notice("Last recording: opened after \(took, privacy: .public) ms")
    }
    self.under = nil
    changed()
    if let error { failed(under.url, error) }
  }

  /// No word of an open after `patience` seconds: the link is a link again.
  private func givenUp(_ number: Int) {
    guard let under, under.number == number else { return }
    Self.log.notice("Last recording: no word of its open after \(Int(Self.patience), privacy: .public) s: the link is back")
    self.under = nil
    changed()
  }

  /// The app a recording opens in, where it plays: the app the Mac opens GIFs with, or the browser when that app
  /// shows a GIF still (Preview, an image editor) or no app opens GIFs (`GIFViewer`). With no browser, the Mac's app
  /// for GIFs all the same. `gifApp`: that app and its bundle identifier. Nil when neither is there.
  nonisolated static func viewer(gifApp: (url: URL, id: String?)?, browser: URL?) -> URL? {
    if let gifApp, !GIFViewer.usesBrowser(insteadOf: gifApp.id) { return gifApp.url }
    return browser ?? gifApp?.url
  }

  /// The app `url` opens in on this Mac now, and its name as the tooltip and the menu say it. What a click does, what
  /// the tooltip says and what the menu's first item says all come from here, so they always agree.
  static func viewer(for url: URL) -> (app: URL, name: String)? {
    let workspace = NSWorkspace.shared
    let gifApp = workspace.urlForApplication(toOpen: url).map { ($0, Bundle(url: $0)?.bundleIdentifier) }
    let browser = URL(string: "https://github.com").flatMap { workspace.urlForApplication(toOpen: $0) }
    return viewer(gifApp: gifApp, browser: browser).map { ($0, RecordingMenu.name(ofApp: $0)) }
  }

  /// The recording opened in the app `viewer(for:)` names. `done` as that app has it.
  static func openWhereItPlays(_ url: URL, done: @escaping (Error?) -> Void) {
    let workspace = NSWorkspace.shared
    let configuration = NSWorkspace.OpenConfiguration()
    let access = Preferences.saveFolder.open()  // held until the other app has the file
    guard let app = viewer(for: url)?.app else {
      log.notice("Last recording: no app known for it, left to the Mac")
      workspace.open(url, configuration: configuration) { _, error in
        access.close()
        done(error)
      }
      return
    }
    log.notice("Last recording: with \(app.lastPathComponent, privacy: .public)")
    workspace.open([url], withApplicationAt: app, configuration: configuration) { _, error in
      access.close()
      done(error)
    }
  }
}

#if DEBUG && !STORE_EDITION
  /// For checking 1.5.0's new parts on the analyzer itself, in debug builds only: with TINYSA_SCREEN_LIVE_CHECK set to
  /// a folder, once the analyzer is on USB the app goes through them as a user would (the frequencies under the graph,
  /// the span picker's Set, the analyzer's own markers on and off, markers turned on at the analyzer, its keypad over
  /// the hold), says what it saw, pictures its window in each, puts the analyzer back as it was and quits.
  extension AppDelegate {
    func liveCheck(out: URL) {
      var log: [String] = []
      func say(_ line: String) {
        log.append(line)
        print("LIVE " + line)
      }
      func picture(_ name: String) {
        guard let image = EditorDemo.picture(of: window) else { return }
        let url = out.appendingPathComponent(name + ".png")
        if let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
          CGImageDestinationAddImage(destination, image, nil)
          CGImageDestinationFinalize(destination)
        }
      }
      func markersShown() -> Bool {
        guard let image, let screen = Snapshot(image) else { return false }
        return AnalyzerMarkers.shown(on: screen)
      }
      // Every tenth of a second: the app's peaks drawn (in the window, in GIFs) over a picture with the analyzer's
      // markers, which should never be for more than the moment before a frame is taken (over USB the window shows the
      // screen as it's drawn, a frame once a sweep is).
      var together = 0
      var looks = 0
      var wasTogether = false
      @MainActor func look() {
        looks += 1
        let both = markersShown() && !Preferences.analyzerMarkers && self.view.showsPeaks
        if both { together += 1 }
        if both, !wasTogether {
          say("  peaks drawn over markers in the window: last frame's markers \(self.markersOnScreen), off until \(self.markersOffUntil.map { String(format: "%+.1f s", $0.timeIntervalSinceNow) } ?? "-"), tunable \(self.status.tunable), \(self.status.note ?? "no note")")
        }
        wasTogether = both
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { look() }
      }
      var gifFrames = 0
      var gifTogether = 0
      var gifChecked = Date.distantPast
      func overlap() -> String {
        let (frames, both, which) = self.gifOverlap(after: gifChecked)
        for line in which { say("  GIF frame with peaks over markers: \(line)") }
        gifFrames += frames
        gifTogether += both
        gifChecked = Date()
        return "peaks drawn over markers so far: window \(together) of \(looks) looks, GIF frames \(gifTogether) of \(gifFrames)"
      }
      let peakHoldBefore = Preferences.peakHold
      var original: SweepRange?
      typealias Step = (seconds: TimeInterval, run: () -> Void)
      var steps: [Step] = []
      steps.append((0, {
        say("connected: \(self.status.source), tunable \(self.status.tunable)")
        look()
        Preferences.peakHold = true
        Preferences.analyzerMarkers = false
        self.session.sweep(nil) { result in
          if case .success(let change) = result { DispatchQueue.main.async { original = change.before } }
        }
      }))
      // The frequencies under the graph.
      steps.append((2, {
        let start = self.view.claimsPress?(100, 315) != nil
        let toggle = self.view.claimsPress?(380, 315) != nil
        let stop = self.view.claimsPress?(440, 315) != nil
        let graph = self.view.claimsPress?(200, 100) != nil
        say("taps: start \(start), STOP switch \(toggle), stop value \(stop), on the graph \(graph) (want true false false false)")
        self.view.onClaimedClick?()
      }))
      steps.append((3, {
        let open = SpanPickerWindow.shown != nil
        say("span picker open after the click: \(open), at \(SpanPickerWindow.shown?.model.span.label ?? "-")")
        if let picker = SpanPickerWindow.shown {
          if let image = EditorDemo.picture(of: picker.window) {
            let url = out.appendingPathComponent("1-picker.png")
            if let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
              CGImageDestinationAddImage(d, image, nil)
              CGImageDestinationFinalize(d)
            }
          }
          picker.model.setSpan(860_000_000, 960_000_000)
          picker.choose()
        }
      }))
      steps.append((4, {
        self.session.sweep(nil) { result in
          DispatchQueue.main.async {
            if case .success(let change) = result { say("after Set: the analyzer sweeps \(change.before.label) (want 860–960 MHz)") }
            if let original { self.session.sweep(original) { _ in } }
          }
        }
      }))
      // The analyzer's own markers, from the Peaks menu.
      steps.append((3, {
        let item = NSMenuItem()
        item.tag = -2
        self.choosePeaks(item)
        say("own markers chosen: peak hold \(Preferences.peakHold), analyzer markers \(Preferences.analyzerMarkers)")
      }))
      steps.append((7, {
        say("markers on the screen: \(markersShown()) (want true)")
        picture("2-own-markers")
        let item = NSMenuItem()
        item.tag = 0
        self.choosePeaks(item)
        say("labels chosen: peak hold \(Preferences.peakHold), analyzer markers \(Preferences.analyzerMarkers)")
      }))
      steps.append((7, {
        say("markers on the screen after labels: \(markersShown()) (want false); \(overlap())")
        picture("3-labels-back")
        // Markers turned on at the analyzer (as its own menu would), the app's peaks on.
        self.session.send(AnalyzerMarkers.on(3)) { _ in }
      }))
      // Another program borrows the analyzer while its markers show (its note in ~/.tinysa-busy, a process running
      // meanwhile), and Labels is chosen then: the markers go off once the app has the analyzer back.
      var borrower: Process?
      steps.append((8, {
        say("markers turned on at the analyzer: peak hold \(Preferences.peakHold) (want false), analyzer markers \(Preferences.analyzerMarkers) (want true); \(overlap())")
        picture("4-markers-noticed")
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["30"]
        try? sleeper.run()
        borrower = sleeper
        try? "\(sleeper.processIdentifier) live check borrower\n".write(to: Integration.borrowFile, atomically: true, encoding: .utf8)
      }))
      steps.append((4, {
        say("lent to another program: settable \(self.status.settable) (want false), \(self.status.source), \(self.status.note ?? "no note")")
        let item = NSMenuItem()
        item.tag = 0
        self.choosePeaks(item)
        say("labels chosen while it's lent: peak hold \(Preferences.peakHold) (want true), analyzer markers \(Preferences.analyzerMarkers) (want false)")
      }))
      steps.append((2, {
        try? FileManager.default.removeItem(at: Integration.borrowFile)
        borrower?.terminate()
      }))
      steps.append((10, {
        say("back from the other program: settable \(self.status.settable) (want true), markers on the screen \(markersShown()) (want false), analyzer markers \(Preferences.analyzerMarkers) (want false), peak hold \(Preferences.peakHold) (want true); \(overlap())")
        picture("4b-labels-after-lend")
      }))
      // The analyzer's markers on again; a keypad opened on the analyzer (a first tap picks START, a second opens its
      // keypad); Labels chosen meanwhile (its "off" waits for the keypad to close), and another program borrows the
      // analyzer before it does: the "off" is kept, and sent once the app has the analyzer back and the keypad is
      // closed, the menu staying on Labels.
      steps.append((3, {
        let item = NSMenuItem()
        item.tag = -2
        self.choosePeaks(item)
        say("own markers chosen again: analyzer markers \(Preferences.analyzerMarkers) (want true)")
      }))
      steps.append((6, {
        say("markers on the screen: \(markersShown()) (want true)")
        self.session.touch(x: 100, y: 315)
        self.session.release(x: 100, y: 315)
      }))
      steps.append((1.5, {
        self.session.touch(x: 100, y: 315)
        self.session.release(x: 100, y: 315)
      }))
      steps.append((4, {
        say("after two taps on START: the screen shows \(self.view.cover) (want numberKeypad)")
        picture("5-keypad")
        let item = NSMenuItem()
        item.tag = 0
        self.choosePeaks(item)
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["30"]
        try? sleeper.run()
        borrower = sleeper
        try? "\(sleeper.processIdentifier) live check borrower\n".write(to: Integration.borrowFile, atomically: true, encoding: .utf8)
      }))
      steps.append((3, {
        say("labels chosen with the keypad open, then lent: off kept \(self.markersOffPending) (want true), settable \(self.status.settable) (want false), analyzer markers \(Preferences.analyzerMarkers) (want false)")
        try? FileManager.default.removeItem(at: Integration.borrowFile)
        borrower?.terminate()
      }))
      steps.append((3, {
        say("back: settable \(self.status.settable) (want true), the screen shows \(self.view.cover) (want numberKeypad, still open)")
        self.escape(nil)
      }))
      // Closed before the "off" is sent again (10 s after it failed), the grace since Labels over: the markers still
      // on don't switch the menu back.
      steps.append((3, {
        say("keypad closed, the off not sent again yet: the screen shows \(self.view.cover) (want graph), markers on the screen \(markersShown()) (want true), analyzer markers \(Preferences.analyzerMarkers) (want false: not switched back)")
      }))
      steps.append((8, {
        say("after the off sent again: markers on the screen \(markersShown()) (want false), off kept \(self.markersOffPending) (want false), analyzer markers \(Preferences.analyzerMarkers) (want false), peak hold \(Preferences.peakHold) (want true); \(overlap())")
        picture("6-after-escape")
        Preferences.peakHold = peakHoldBefore
        Preferences.analyzerMarkers = false
        self.session.send(AnalyzerMarkers.off) { _ in }
      }))
      steps.append((3, {
        try? log.joined(separator: "\n").write(to: out.appendingPathComponent("live.txt"), atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
      }))
      func run(_ k: Int) {
        guard k < steps.count else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + steps[k].seconds) {
          steps[k].run()
          run(k + 1)
        }
      }
      // Once the analyzer is on USB here.
      func wait(_ tries: Int) {
        if status.tunable {
          run(0)
        } else if tries > 0 {
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { wait(tries - 1) }
        } else {
          say("the analyzer never came on USB here: \(status.source) \(status.note ?? "")")
          NSApp.terminate(nil)
        }
      }
      wait(60)
    }

    /// The recent frames after `checked` (the hold replayed over them as a GIF draws it), and how many of them show
    /// the analyzer's markers with the app's peaks drawn too.
    func gifOverlap(after checked: Date) -> (frames: Int, together: Int, which: [String]) {
      session.drainFrames()
      guard let clip = session.recorder.recent() else { return (0, 0, []) }
      let window = Preferences.peakWindow
      let replayed = clip.peaksReplayed(
        window: window, fresh: false, count: Preferences.peakCount, rule: Preferences.peakRule(),
        passingOverMarkers: true)
      var frames = 0
      var together = 0
      var which: [String] = []
      let clock = DateFormatter()
      clock.dateFormat = "HH:mm:ss.SSS"
      for (i, frame) in replayed.frames.enumerated() where frame.time > checked {
        guard let screen = frame.snapshot() else { continue }
        frames += 1
        if ScreenState.of(screen) == .graph, AnalyzerMarkers.shown(on: screen), replayed.peaks(at: frame.time) != nil {
          together += 1
          // Which frame, and the window's notes around it (its hold's state, drawn or held back), to tell why.
          let next = i + 1 < replayed.frames.count ? replayed.frames[i + 1].time : Date.distantFuture
          let notes = clip.peaks.filter { $0.time > frame.time.addingTimeInterval(-2) && $0.time < min(next, frame.time + 3) }
            .map { "\(clock.string(from: $0.time)) \($0.state == nil ? "none" : "held")\($0.hidden ? " hidden" : "")" }
          which.append(
            "frame \(clock.string(from: frame.time)) (next \(next == .distantFuture ? "-" : clock.string(from: next))), notes: \(notes.joined(separator: ", "))")
        }
      }
      return (frames, together, which)
    }

    /// 1.6.0's parts with a program feeding the pictures, in debug builds only: with
    /// TINYSA_SCREEN_LIVE_FED_CHECK set to a folder, once the feeder's pictures come the app opens the span picker as a
    /// user would, sets a span with it (borrowing the analyzer from the feeder), sees it on the feeder's next
    /// pictures, sets the span back, and with TINYSA_SCREEN_LIVE_FED_MARKERS set goes through the Peaks menu's two
    /// sides with a feeder that follows the window's choice of markers. It says what it saw and how long each took,
    /// pictures the window, and quits.
    func liveFedCheck(out: URL) {
      var log: [String] = []
      let began = Date()
      func say(_ line: String) {
        let stamped = String(format: "%6.1f s  ", Date().timeIntervalSince(began)) + line
        log.append(stamped)
        print("LIVE " + stamped)
      }
      func picture(_ name: String, _ window: NSWindow? = nil) {
        guard let image = EditorDemo.picture(of: window ?? self.window) else { return }
        let url = out.appendingPathComponent(name + ".png")
        if let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
          CGImageDestinationAddImage(destination, image, nil)
          CGImageDestinationFinalize(destination)
        }
      }
      func markersShown() -> Bool {
        guard let image, let screen = Snapshot(image) else { return false }
        return AnalyzerMarkers.shown(on: screen)
      }
      // The span the latest picture's labels say, read from it now (the peak hold reads them only now and then).
      func screenSpan() -> String {
        guard let image, let screen = Snapshot(image), let graph = Graph.find(on: screen),
          let scale = GraphScale.read(graph, on: screen)
        else { return "-" }
        return SweepRange(start: scale.start, stop: scale.stop).label
      }
      // Every tenth of a second through the whole check: the app's peaks drawn (in the window, in GIFs) over a picture
      // with the analyzer's markers, which should never be.
      var together = 0
      var looks = 0
      var wasTogether = false
      var finished = false
      var gifFrames = 0
      var gifTogether = 0
      var gifChecked = Date.distantPast
      @MainActor func look() {
        guard !finished else { return }
        looks += 1
        let both = markersShown() && !Preferences.analyzerMarkers && self.view.showsPeaks
        if both { together += 1 }
        if both, !wasTogether {
          say("  peaks drawn over markers in the window: last frame's markers \(self.markersOnScreen), feeder \(self.status.feeder ?? "-") says \(self.status.feederMarkers ?? "no key"), off until \(self.markersOffUntil.map { String(format: "%+.1f s", $0.timeIntervalSinceNow) } ?? "-"), tunable \(self.status.tunable)")
        }
        wasTogether = both
        // GIF frames as a GIF would draw them, every 20 s (the recent frames are kept a minute or more).
        if looks % 200 == 0 {
          let (frames, both, which) = self.gifOverlap(after: gifChecked)
          for line in which { say("  GIF frame with peaks over markers: \(line)") }
          gifFrames += frames
          gifTogether += both
          gifChecked = Date()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { look() }
      }
      look()
      func finish() {
        finished = true
        let (frames, both, which) = self.gifOverlap(after: gifChecked)
        for line in which { say("  GIF frame with peaks over markers: \(line)") }
        say("peaks drawn over the analyzer's markers: in the window \(together) of \(looks) looks, in GIF frames \(gifTogether + both) of \(gifFrames + frames) (want 0)")
        try? log.joined(separator: "\n").write(to: out.appendingPathComponent("live.txt"), atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
      }
      /// Waits (checking every half second, up to `seconds`) for `done`, then goes on with how long it took, or nil.
      func until(_ seconds: TimeInterval, _ done: @escaping () -> Bool, then next: @escaping (TimeInterval?) -> Void) {
        let start = Date()
        func look() {
          if done() { return next(Date().timeIntervalSince(start)) }
          if Date().timeIntervalSince(start) > seconds { return next(nil) }
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { look() }
        }
        look()
      }
      Preferences.peakHold = true
      Preferences.analyzerMarkers = false
      let target = SweepRange(start: 860_000_000, stop: 960_000_000)
      var original = SweepRange(start: 902_000_000, stop: 928_000_000)
      func setBack() {
        let asked = Date()
        say("setting the span back to \(original.label), borrowed")
        session.sweep(original) { result in
          DispatchQueue.main.async {
            switch result {
            case let .success(change):
              say(String(format: "set back: %@ after %.1f s", change.after.label, Date().timeIntervalSince(asked)))
            case let .failure(error): say("couldn't set it back: \(error)")
            }
            until(20, { self.status.feeder != nil && self.status.note == nil && screenSpan() == original.label }) { took in
              say("the feeder's pictures show \(screenSpan()) again" + (took.map { String(format: " after %.1f s", $0) } ?? " (not within 20 s)"))
              picture("4-back")
              if ProcessInfo.processInfo.environment["TINYSA_SCREEN_LIVE_FED_CLI"] != nil { commandLine() } else { afterSpan() }
            }
          }
        }
      }
      func afterSpan() {
        if ProcessInfo.processInfo.environment["TINYSA_SCREEN_LIVE_FED_MARKERS"] != nil { markers() } else { finish() }
      }
      /// `tinysa-screen sweep` as a person would type it, through the app's control socket: there and back.
      func commandLine() {
        func sweep(_ range: SweepRange, then next: @escaping () -> Void) {
          let asked = Date()
          DispatchQueue.global().async {
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            tool.arguments = ["sweep", "--start", "\(range.start)", "--stop", "\(range.stop)"]
            tool.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("TINYSA_SCREEN_LIVE") }
            let pipe = Pipe()
            tool.standardOutput = pipe
            tool.standardError = pipe
            try? tool.run()
            tool.waitUntilExit()
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            DispatchQueue.main.async {
              say(
                String(format: "command line sweep %@: exit %d after %.1f s: ", range.label, tool.terminationStatus, Date().timeIntervalSince(asked))
                  + output.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " / "))
              next()
            }
          }
        }
        sweep(SweepRange(start: 870_000_000, stop: 950_000_000)) {
          until(20, { self.status.feeder != nil && self.status.note == nil && screenSpan() == "870–950 MHz" }) { took in
            say("the feeder's pictures show \(screenSpan())" + (took.map { String(format: " after %.1f s", $0) } ?? " (not within 20 s)"))
            sweep(original) {
              until(20, { self.status.feeder != nil && self.status.note == nil && screenSpan() == original.label }) { took in
                say("and \(screenSpan()) again" + (took.map { String(format: " after %.1f s", $0) } ?? " (not within 20 s)"))
                afterSpan()
              }
            }
          }
        }
      }
      func markers() {
        say("feeder's markers: \(status.feederMarkers ?? "no key") (want off, as the window shows its peaks)")
        until(10, { self.status.feederMarkers == "off" && !markersShown() }) { took in
          say("markers off on the screen: \(!markersShown())" + (took.map { String(format: " (%.1f s)", $0) } ?? " (not within 10 s)"))
          picture("5-labels-no-markers")
          let item = NSMenuItem()
          item.tag = -2
          self.choosePeaks(item)
          say("own markers chosen: peak hold \(Preferences.peakHold), analyzer markers \(Preferences.analyzerMarkers), file \(FeedMarkers.wanted ? "on" : "off")")
          until(15, { self.status.feederMarkers == "on" }) { took in
            say("feeder says markers on" + (took.map { String(format: " after %.1f s", $0) } ?? " (not within 15 s)"))
            until(40, { markersShown() }) { took in
              say("its markers on the screen: \(markersShown())" + (took.map { String(format: " (%.1f s)", $0) } ?? " (none within 40 s: no peaks to mark?)"))
              picture("6-own-markers")
              let labels = NSMenuItem()
              labels.tag = 0
              self.choosePeaks(labels)
              say("labels chosen: peak hold \(Preferences.peakHold), analyzer markers \(Preferences.analyzerMarkers), file \(FeedMarkers.wanted ? "on" : "off")")
              // Until the feeder says its markers are off, the app's peaks wait: never both at once.
              var overlap = false
              var gifOverlap = false
              var looks = 0
              @MainActor func watchOverlap() {
                if self.status.feederMarkers == "on" {
                  looks += 1
                  if self.view.showsPeaks { overlap = true }
                  if self.session.recorder.recent()?.peaks(at: Date()) != nil { gifOverlap = true }
                  DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { watchOverlap() }
                } else {
                  say("the app's peaks held back while the feeder's markers were on: window \(!overlap), GIFs \(!gifOverlap) (\(looks) looks)")
                }
              }
              watchOverlap()
              until(15, { self.status.feederMarkers == "off" && !markersShown() }) { took in
                say("markers gone again" + (took.map { String(format: " after %.1f s", $0) } ?? " (not within 15 s)"))
                picture("7-labels-again")
                // Two pictures in a row more, to see the app doesn't take its peaks back off.
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                  say("still the app's peaks: peak hold \(Preferences.peakHold) (want true), analyzer markers \(Preferences.analyzerMarkers) (want false), drawn \(self.view.showsPeaks) (want true), in GIFs \(self.session.recorder.recent()?.peaks(at: Date()) != nil) (want true)")
                  // A marker turned on by a click on the picture, the feeder still saying "off" (a stand-in feeder
                  // shows one while this file is there): the app steps aside and says the analyzer's markers are on.
                  if ProcessInfo.processInfo.environment["TINYSA_SCREEN_LIVE_FED_TURN_ON"] != nil { return turnOn() }
                  guard let click = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LIVE_FED_CLICK"] else { return finish() }
                  FileManager.default.createFile(atPath: click, contents: Data())
                  until(30, { Preferences.analyzerMarkers }) { took in
                    say(
                      "a marker turned on there: the menu on the analyzer's markers \(Preferences.analyzerMarkers)"
                        + (took.map { String(format: " after %.1f s", $0) } ?? " (not within 30 s)")
                        + ", peak hold \(Preferences.peakHold) (want false), file \(FeedMarkers.wanted ? "on" : "off") (want on)")
                    picture("8-marker-noticed")
                    try? FileManager.default.removeItem(atPath: click)
                    finish()
                  }
                }
              }
            }
          }
        }
      }
      /// A marker turned on at the analyzer while the app's peaks show (marker 5, through a borrow): the app steps
      /// aside; then the app's peaks chosen again turn every marker off, that one too.
      func turnOn() {
        say("turning marker 5 on at the analyzer, borrowed from the feeder")
        session.send(["marker 5 on"]) { result in
          DispatchQueue.main.async { say("marker 5 on: \(result)") }
        }
        until(45, { Preferences.analyzerMarkers }) { took in
          say(
            "the menu on the analyzer's markers \(Preferences.analyzerMarkers)"
              + (took.map { String(format: " after %.1f s", $0) } ?? " (not within 45 s)")
              + ", peak hold \(Preferences.peakHold) (want false), file \(FeedMarkers.wanted ? "on" : "off") (want on)")
          picture("8-marker-noticed")
          let saysBefore = self.status.feederMarkers ?? "no key"
          let shownBefore = self.markersOnScreen
          let labels = NSMenuItem()
          labels.tag = 0
          self.choosePeaks(labels)
          say("labels chosen again: file \(FeedMarkers.wanted ? "on" : "off"); the feeder said \(saysBefore), markers on the last picture \(shownBefore), so the app \(self.markersOffPending ? "turns them off itself if they still show in 3 s, through a borrow" : "waits for the feeder")")
          until(20, { self.status.feederMarkers == "off" && !markersShown() }) { took in
            say("every marker off again, marker 5 too" + (took.map { String(format: " after %.1f s", $0) } ?? " (not within 20 s)"))
            picture("9-all-off")
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
              say("still the app's peaks: peak hold \(Preferences.peakHold) (want true), analyzer markers \(Preferences.analyzerMarkers) (want false)")
              finish()
            }
          }
        }
      }
      // With TINYSA_SCREEN_LIVE_FED_WATCH=<seconds>: only what the feeder says of the markers, and what the screen
      // shows, once a second from the window's opening; nothing changed.
      if let watch = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LIVE_FED_WATCH"].flatMap(Double.init) {
        let opened = Date()
        // With TINYSA_SCREEN_LIVE_FED_REFUSE: a span asked at once, of a feeder that doesn't lend (a stand-in).
        if ProcessInfo.processInfo.environment["TINYSA_SCREEN_LIVE_FED_REFUSE"] != nil {
          DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            self.session.sweep(SweepRange(start: 860_000_000, stop: 960_000_000)) { result in
              DispatchQueue.main.async {
                say("a span asked of it: \(result); lends \(self.status.lends), own markers available \(self.ownMarkersAvailable)")
              }
            }
          }
        }
        func tick() {
          say("feeder \(self.status.feeder ?? "-") \(self.status.note == nil ? "live" : "noted"), its markers \(self.status.feederMarkers ?? "no key"), markers on the screen \(markersShown()), peak hold \(Preferences.peakHold), drawn \(self.view.showsPeaks), analyzer markers chosen \(Preferences.analyzerMarkers), file \(FeedMarkers.wanted ? "on" : "off"), why said \(self.markersNotOursSaid == .distantPast ? "never" : "yes")")
          if Date().timeIntervalSince(opened) >= watch { return finish() }
          DispatchQueue.main.asyncAfter(deadline: .now() + 1) { tick() }
        }
        return tick()
      }
      say("waiting for the feeder's pictures")
      // With TINYSA_SCREEN_LIVE_FED_SKIP_SPAN, the Peaks menu's part alone (a stand-in feeder, which lends nothing).
      let skipSpan = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LIVE_FED_SKIP_SPAN"] != nil
      until(90, { self.status.feeder != nil && self.status.note == nil && (skipSpan || (self.status.borrowable && screenSpan() != "-")) }) { took in
        if took != nil, skipSpan {
          say("fed by \(self.status.feeder ?? "-"), markers \(self.status.feederMarkers ?? "no key"); the span part skipped")
          return markers()
        }
        guard took != nil else {
          say("no feeder that lends: \(self.status.source) \(self.status.note ?? "") borrowable \(self.status.borrowable)")
          return finish()
        }
        if let image = self.image, let screen = Snapshot(image), let graph = Graph.find(on: screen),
          let read = GraphScale.read(graph, on: screen)
        {
          original = SweepRange(start: read.start, stop: read.stop)
        }
        say("fed by \(self.status.feeder ?? "-"), borrowable \(self.status.borrowable), markers \(self.status.feederMarkers ?? "no key"), the screen at \(original.label)")
        self.bands.chooseSpan(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
          guard let picker = SpanPickerWindow.shown else {
            say("the picker didn't open")
            return finish()
          }
          say("picker open at \(picker.model.span.label), Set enabled \(picker.model.cantSet == nil), note: \(picker.model.setNote ?? "-")")
          picture("1-picker", picker.window)
          picker.model.setSpan(target.start, target.stop)
          let asked = Date()
          picker.choose()
          say("Set pressed for \(target.label)")
          var sawLent = false
          until(25, {
            if self.status.feeder == nil { sawLent = true }  // on USB here: the analyzer lent to this app
            return self.status.feeder != nil && self.status.note == nil && screenSpan() == target.label
          }) { took in
            say(
              "the feeder's pictures show \(screenSpan())"
                + (took.map { String(format: " %.1f s after Set", $0) } ?? " (not \(target.label) within 25 s)")
                + ", the analyzer on USB here meanwhile: \(sawLent)")
            _ = asked
            picture("2-after-set")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
              picture("3-fed-again")
              setBack()
            }
          }
        }
      }
    }
  }
#endif


#if DEBUG
  /// The title bar checked at every width, in debug builds only (TINYSA_SCREEN_SHOWCASE_TOOLBAR set to a PNG of the
  /// analyzer's screen; pictures and the report, `toolbar.txt`, to TINYSA_SCREEN_EDITOR_SNAPSHOTS/toolbar), the window
  /// drawn, never shown, as for the README's pictures, the peak hold on (Clear Peaks shown). First, each step: the
  /// narrowest width at which it leaves every item and every gap between them in the title bar, against the width
  /// `fitToolbar` reckons it needs (less, and the gaps or an item would go before the next step is taken; more, and
  /// room is left empty). Then every width from 1,600 points to the narrowest and back, fitted as a resize fits it: the
  /// step taken (each only after the one before, back in the same order), any item or gap the toolbar left out after
  /// all (none should be), and the room left empty beside the items. Without the Last recording link, then with it.
  /// Lines with FAIL are what's wrong; the app quits when done, with 1 for a failure.
  extension AppDelegate {
    /// A label added by hand pictured (TINYSA_SCREEN_SHOWCASE_HAND, a PNG of the analyzer's screen), to
    /// TINYSA_SCREEN_EDITOR_SNAPSHOTS/hand: the window's own hold on the screen (Number of peaks 3, its labels read with
    /// the Mac's text recognition), its highest unlabelled top labelled by hand as a ⌘-click there does, and the window
    /// pictured with Peaks › Labels, Box and the Side List, with a GIF's frame of it (the app's look). Drawn, never shown.
    func handLabelShowcase(screen: URL) {
      let environment = ProcessInfo.processInfo.environment
      guard let out = environment["TINYSA_SCREEN_EDITOR_SNAPSHOTS"].map({ URL(fileURLWithPath: $0) }),
        let image = NSImage(contentsOf: screen)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
        let snapshot = Snapshot(image)
      else {
        print("TINYSA_SCREEN_SHOWCASE_HAND: a PNG of the analyzer's screen; TINYSA_SCREEN_EDITOR_SNAPSHOTS: a folder")
        exit(1)
      }
      let pictures = out.appendingPathComponent("hand")
      try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
      NSApp.appearance = NSAppearance(named: .darkAqua)
      status = Status(source: "tinySA Ultra", note: nil, controllable: true, tunable: true, instrument: .tinySA)
      Preferences.defaults.set(true, forKey: Preferences.Key.peakHold)
      Preferences.defaults.set(PeakDisplay.labels.rawValue, forKey: Preferences.Key.peakDisplay)
      Preferences.defaults.set(3, forKey: Preferences.Key.peakCount)
      updatePeakHold()
      session(session, show: image)
      EditorDemo.drawInFront(window)
      ToolbarLook.drawnInFront = true
      let hold = peakHold
      DispatchQueue.global(qos: .userInitiated).async {
        hold.add(snapshot, at: Date())
        let (read, _) = hold.labelsRead(by: Date().addingTimeInterval(240))
        DispatchQueue.main.async { [self] in
          // The highest top a ⌘-click would label: the line scanned as clicks on it would find its tops.
          let tops = read.map { read in
            read.rows.indices.compactMap { i -> PeakHold.Top? in
              guard let row = read.rows[i], case .top(let top) = PeakHold.handPick(at: read.graph.left + i, row, in: read)
              else { return nil }
              return top
            }
          } ?? []
          guard let read, read.scale != nil, let top = tops.min(by: { $0.row < $1.row }) else {
            print(
              "The screen's labels weren't read (\(read == nil ? "no state" : read?.scale == nil ? "no scale" : "read")), "
                + "or no top is left unlabelled (\(read.map { PeakHold.unlabelled(in: $0).count } ?? 0))")
            exit(1)
          }
          let pick = hold.label(at: top.column, top.row)
          print("⌘-click at \(top.column) \(top.row): \(pick)")
          guard case .top = pick, let state = hold.state else { exit(1) }
          for peak in state.peaks {
            print(
              "peak \(peak.number)\(peak.byHand ? " (by hand)" : ""): column \(peak.column), "
                + "\(peak.frequency.map { String(format: "%.3f MHz", Double($0) / 1e6) } ?? "?"), "
                + "\(peak.level.map { String(format: "%.1f dBm", $0) } ?? "?")")
          }
          func picture(_ name: String, after: TimeInterval, then: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + after) { [self] in
              window.contentView?.layoutSubtreeIfNeeded()
              Showcase.save(Showcase.picture(of: window), pictures.appendingPathComponent(name + ".png"))
              then()
            }
          }
          self.peaksChanged(state)
          picture("window-labels", after: 0.5) { [self] in
            Preferences.defaults.set(PeakDisplay.box.rawValue, forKey: Preferences.Key.peakDisplay)
            self.updatePeakHold()
            self.peaksChanged(state)
            picture("window-box", after: 0.5) { [self] in
              Preferences.defaults.set(PeakDisplay.labels.rawValue, forKey: Preferences.Key.peakDisplay)
              Preferences.defaults.set(true, forKey: Preferences.Key.sideList)
              self.updatePeakHold()
              self.peaksChanged(state)
              picture("window-list", after: 0.8) {
                let options = GIFOptions(
                  scale: 2, showsDate: true, showsTime: true,
                  peaks: PeakLook(
                    color: Preferences.peakColor.gifColor, readouts: .labels,
                    labelColor: Preferences.peakLabelColor.gifColor))
                let frame = GIF.still(snapshot, caption: Caption(clock: Date()), options: options, peaks: state)
                if let still = frame.image() {
                  Showcase.save(still, pictures.appendingPathComponent("gif-frame.png"))
                }
                print("Pictured in \(pictures.path)")
                exit(0)
              }
            }
          }
        }
      }
    }

    /// How the toolbar fits while recording, for a check of both looks (`BothLooksTests`): Record as while recording,
    /// its time going on, the toolbar fitted after each tick. A line "settle": the fits, the times Last recording's
    /// picture was made meanwhile, and the fits a button's width asked for. The picture made at every step measured,
    /// and fits asked by the measuring, hung the app (1.8.0).
    func settleReport() -> String {
      let (passes, pictures, asks) = (fitPasses, lastGIFButton.picturesMade, fitAsks)
      fitQueued = true  // as one queued: the asks are counted, none run in the middle of this
      recordButton.image = ToolbarLook.symbol("stop.fill")
      recordButton.contentTintColor = Look.danger
      if ToolbarLook.glass { recordButton.state = .on }
      for tick in 0..<6 {
        recordButton.title = "Stop 0:\(19 + tick)"
        fitToolbar()
      }
      fitQueued = false
      let line = "settle \(fitPasses - passes) \(lastGIFButton.picturesMade - pictures) \(fitAsks - asks)\n"
      updateGIFControls()
      return line
    }

    /// What the title bar holds now, for a check of the showcase's pictures (`BothLooksTests`): the look and the step
    /// the buttons are at, then a line for each item that isn't a gap, with its name, its place in the window's
    /// frame in points from the top left, and whether the toolbar has it in (not moved to a » menu).
    func toolbarReport() -> String {
      guard let toolbar = window.toolbar, let frame = window.contentView?.superview else { return "" }
      frame.layoutSubtreeIfNeeded()
      let visible = toolbar.visibleItems ?? []
      var lines = ["look \(ToolbarLook.glass ? "glass" : "own") step \(toolbarFit) width \(Int(window.frame.width))"]
      for item in toolbar.items
      where item.itemIdentifier != .flexibleSpace && item.itemIdentifier != .windowTitle
        && !ToolbarPlan.isGap(item.itemIdentifier)
      {
        let place = item.view.map { $0.convert($0.bounds, to: frame) } ?? .zero
        let top = frame.bounds.height - place.maxY
        lines.append(
          "item \(item.itemIdentifier.rawValue)|\(item.label)|\(Int(place.minX.rounded())) \(Int(top.rounded())) "
            + "\(Int(place.width.rounded())) \(Int(place.height.rounded()))|\(visible.contains(item) ? "in" : "out")")
      }
      return lines.joined(separator: "\n") + "\n"
    }

    /// Where a press lands in the window as it is now, for a check of both looks (`BothLooksTests`): a line for the
    /// window (whether it moves, whether by its background, whether it resizes), then a line for each place a press
    /// can begin, with the place's name, its point in the window's frame from the top left, what takes the press there
    /// and whether a drag begun there is the window's ("moves") or stays with what took it ("keeps"). What takes it:
    /// "bar" and the view's class (the title bar or the toolbar's own room), "item" and its name, "picture", "band"
    /// (the empty space around the picture, whose drag the picture's view gives the window), "edge" (the same view
    /// inside the window's resize band, which it leaves to the window), "frame" (the window's own frame, as along its
    /// edges, where it resizes), "list", "list space" (the list's empty space, whose drag `ListSpace` gives the
    /// window), or else "content" and the view's class.
    func pressReport() -> String {
      guard let toolbar = window.toolbar, let frame = window.contentView?.superview, let content = window.contentView
      else { return "" }
      frame.layoutSubtreeIfNeeded()
      let height = frame.bounds.height
      var lines = [
        "window movable \(window.isMovable) byBackground \(window.isMovableByWindowBackground) "
          + "resizable \(window.styleMask.contains(.resizable))",
        // One move for a press in the title bar, so a drag across screens stays under the pointer (`MainWindow`).
        "window class \(type(of: window))",
        // The toolbar's own menu is off, and its display mode is the app's.
        "toolbar customization \(toolbar.allowsUserCustomization) autosaves \(toolbar.autosavesConfiguration) "
          + "icons only \(toolbar.displayMode == .iconOnly) display menu \(Self.displayMenuOffered(toolbar))",
        // The peaks ringed for the list's rows (highlighted, and the one under the pointer): how many rows ask for a
        // ring, and how many of their peaks the picture has.
        "rings \(view.peakRingsDrawn) drawn for \(view.highlightedPeaks.count) rows, \(peakList.highlighted.count) highlighted",
        "label color \(Preferences.peakLabelColor.rawValue) \(PeakColor.look(Preferences.peakLabelColor.color)), "
          + "theme color \(PeakColor.look(ThemeColor.color)) as \(ThemeColor.chosen.rawValue)",
        // A double-click on the clear title bar's empty room: the title bar's own to handle in the app's own look,
        // the content's in macOS 26's (`TitleBarDoubleClick`).
        "window double-click \(TitleBarDoubleClick.handler(of: window))",
      ]
      let items = (toolbar.visibleItems ?? []).filter {
        $0.itemIdentifier != .flexibleSpace && $0.itemIdentifier != .windowTitle && !ToolbarPlan.isGap($0.itemIdentifier)
          && $0.view != nil
      }
      // A press at a point of the window (its own coordinates, from the bottom left). A drag is the window's from the
      // empty space around the picture (the view's own doing), and from a view that lets the window move
      // (`mouseDownCanMoveWindow`) in the title bar's strip, or anywhere in a window that moves by its background.
      let bar = window.barOverContent
      func press(_ name: String, _ point: NSPoint) {
        let hit = frame.hitTest(point)
        var taker = "nothing"
        var moves = false
        if let hit {
          let lets = hit.mouseDownCanMoveWindow && (point.y > height - bar || window.isMovableByWindowBackground)
          if hit === view || hit.isDescendant(of: view) {
            let inView = view.convert(point, from: nil)
            if view.pictureArea.contains(inView) {
              taker = "picture"
            } else if view.dragArea.contains(inView) {
              (taker, moves) = ("band", true)
            } else {
              taker = "edge"
            }
          } else if hit === listView || hit.isDescendant(of: listView) {
            // The list's empty space gives the window its drag itself (`ListSpace`), as the band does.
            (taker, moves) = hit is ListSpace.SpaceView ? ("list space", true) : ("list", lets)
          } else if let item = items.first(where: { hit === $0.view || hit.isDescendant(of: $0.view!) }) {
            (taker, moves) = ("item \(item.itemIdentifier.rawValue)", lets)
          } else if hit === frame {
            // The window's own frame takes it: its resize band along the edges.
            taker = "frame"
          } else if hit === content || hit.isDescendant(of: content) {
            (taker, moves) = ("content \(type(of: hit))", lets)
          } else {
            (taker, moves) = ("bar \(type(of: hit))", lets)
          }
        }
        lines.append(
          "press \(name)|\(Int(point.x.rounded())) \(Int((height - point.y).rounded()))|\(taker)|\(moves ? "moves" : "keeps")")
      }
      func middle(_ view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }
      // The title bar: over the window's title (the toolbar's title item, the title bar's to drag and double-click),
      // and in the widest room between two of its buttons.
      if titleView.window != nil, !titleView.isHiddenOrHasHiddenAncestor {
        press("title", titleView.convert(NSPoint(x: titleView.bounds.midX, y: titleView.bounds.midY), to: nil))
      } else {
        press("title", NSPoint(x: 150, y: height - bar / 2))
      }
      let places = items.map { $0.view!.convert($0.view!.bounds, to: nil) }.sorted { $0.minX < $1.minX }
      // The room between each two of the buttons, where there's any: numbered from the left.
      let rooms = zip(places, places.dropFirst()).map { ($1.minX - $0.maxX, ($0.maxX + $1.minX) / 2) }.filter { $0.0 >= 3 }
      for (k, room) in rooms.enumerated() { press("toolbar room \(k + 1)", NSPoint(x: room.1, y: height - bar / 2)) }
      if let first = places.first, first.minX > 260 {
        press("before the buttons", NSPoint(x: first.minX - 20, y: height - bar / 2))
      }
      // Each button: the first control of an item that holds several (the middle of a row may be the room between).
      func control(in view: NSView) -> NSView? {
        view is NSControl ? view : view.subviews.lazy.compactMap(control).first
      }
      for item in items { press("item \(item.itemIdentifier.rawValue)", middle(control(in: item.view!) ?? item.view!)) }
      // The picture, the empty space around it and the window's edges.
      let picture = view.convert(view.pictureArea, to: nil)
      let whole = view.convert(view.bounds, to: nil)
      press("picture", NSPoint(x: picture.midX, y: picture.midY))
      if whole.maxY - picture.maxY >= 12 { press("above the picture", NSPoint(x: picture.midX, y: (whole.maxY + picture.maxY) / 2)) }
      if picture.minY - whole.minY >= 12 { press("below the picture", NSPoint(x: picture.midX, y: (whole.minY + picture.minY) / 2)) }
      if picture.minX - whole.minX >= 12 { press("left of the picture", NSPoint(x: (whole.minX + picture.minX) / 2, y: picture.midY)) }
      if whole.maxX - picture.maxX >= 12 { press("right of the picture", NSPoint(x: (whole.maxX + picture.maxX) / 2, y: picture.midY)) }
      press("left edge", NSPoint(x: 2, y: whole.midY))
      press("bottom edge", NSPoint(x: whole.midX, y: 2))
      // The side list: its header's row and the empty space under its rows.
      if listShown, listView.window === window {
        let list = listView.convert(listView.bounds, to: nil)
        // Across the header's row: the middle of each stretch of its empty space, and of each control between.
        let row = list.maxY - (8 + HeaderControlStyle.height / 2) * peakList.textSize.scale
        var runs: [(space: Bool, from: CGFloat, to: CGFloat)] = []
        for x in stride(from: list.minX + 0.5, to: list.maxX - ScreenView.resizeBand, by: 1) {
          let space = frame.hitTest(NSPoint(x: x, y: row)) is ListSpace.SpaceView
          if runs.last?.space == space { runs[runs.count - 1].to = x } else { runs.append((space, x, x)) }
        }
        for (k, gap) in runs.filter({ $0.space }).enumerated() {
          press("list header gap \(k + 1)", NSPoint(x: (gap.from + gap.to) / 2, y: row))
        }
        for (k, control) in runs.filter({ !$0.space && $0.to - $0.from >= 8 }).enumerated() {
          press("list header control \(k + 1)", NSPoint(x: (control.from + control.to) / 2, y: row))
        }
        // The first row, and the empty space under the last where the rows don't fill the list.
        if let rows = peakList.scrollView?.documentView.map({ $0.convert($0.bounds, to: nil) }), rows.height > 12 {
          press("list row", NSPoint(x: list.midX, y: rows.maxY - 12))
          lines.append("list rows \(Int(rows.height.rounded())) of \(Int((peakList.scrollView?.frame.height ?? 0).rounded()))")
        }
        press("list space", NSPoint(x: list.midX, y: list.minY + 40))
        press("right edge", NSPoint(x: frame.bounds.maxX - 2, y: list.midY))
      }
      // How far the picture, and the area where the pointer is the picture's, are from the window's left, right and
      // bottom edges: the pointer's area stays out of the window's resize band (`ScreenView.pointerRect`).
      for (name, area) in [("picture", picture), ("pointer", view.convert(view.pointerRect, to: nil))] {
        lines.append(
          "\(name) left \(Int(area.minX.rounded())) right \(Int((frame.bounds.maxX - area.maxX).rounded())) "
            + "bottom \(Int(area.minY.rounded()))")
      }
      // The gap seen at the picture's left and at its right, up to the side list's words while it shows
      // (`PictureSides`).
      let right = listShown ? listView.convert(listView.bounds, to: nil).minX + peakList.sideRoom : frame.bounds.maxX
      lines.append("gap left \(Int(picture.minX.rounded())) right \(Int((right - picture.maxX).rounded()))")
      return lines.joined(separator: "\n") + "\n"
    }

    /// Whether a press in the title bar's strip can reach the picture's view, for a check of both looks
    /// (`BothLooksTests`): a line for the window as it is and after each thing that lays it out again (the peaks
    /// paused and played, the window moved and put back, made larger and put back, the side list hidden and shown),
    /// with where the picture's view begins under the window's top, the bar's height, how many points of the strip
    /// reach the picture's view (every second point across the window at three heights in the bar), and how many do
    /// just below the bar, where the view begins. The window ends as it began. Not for a window on the screen.
    func barReport() -> String {
      guard let frame = window.contentView?.superview else { return "" }
      var lines: [String] = []
      let bar = window.barOverContent
      func look(_ state: String) {
        frame.layoutSubtreeIfNeeded()
        let height = frame.bounds.height
        func reached(_ down: CGFloat) -> Int {
          stride(from: CGFloat(2), to: frame.bounds.width, by: 2).filter { x in
            frame.hitTest(NSPoint(x: x, y: height - down)).map { $0 === view || $0.isDescendant(of: view) } ?? false
          }.count
        }
        let top = height - view.convert(view.bounds, to: nil).maxY
        lines.append(
          "bar \(state)|\(Int(top.rounded()))|\(Int(bar.rounded()))|\(reached(3) + reached(bar / 2) + reached(bar - 2))|"
            + "\(reached(bar + 3))")
      }
      look("as it is")
      let paused = peakList.paused
      peakList.paused = !paused
      look("paused")
      peakList.paused = paused
      look("played")
      let home = window.frame
      window.setFrameOrigin(NSPoint(x: home.minX + 34, y: home.minY - 21))
      look("moved")
      window.setFrame(home, display: true)
      look("put back")
      window.setFrame(home.insetBy(dx: -20, dy: -20), display: true)
      look("larger")
      window.setFrame(home, display: true)
      look("as large as before")
      if listShown {
        showList(false)
        look("list hidden")
        showList(true)
        look("list shown")
      }
      return lines.joined(separator: "\n") + "\n"
    }

    func toolbarSweep(screen: URL) {
      let environment = ProcessInfo.processInfo.environment
      guard let out = environment["TINYSA_SCREEN_EDITOR_SNAPSHOTS"].map({ URL(fileURLWithPath: $0) }),
        let image = NSImage(contentsOf: screen)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
        let toolbar = window.toolbar, let frame = window.contentView?.superview
      else {
        print("TINYSA_SCREEN_SHOWCASE_TOOLBAR: a PNG of the analyzer's screen; TINYSA_SCREEN_EDITOR_SNAPSHOTS: a folder")
        exit(1)
      }
      let pictures = out.appendingPathComponent("toolbar")
      try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
      NSApp.appearance = NSAppearance(named: Showcase.lookAsked ?? .darkAqua)  // TINYSA_SCREEN_SHOWCASE_LOOK=light too
      if let title = environment["TINYSA_SCREEN_SHOWCASE_TITLE"] { titleText = title }  // as a release names itself
      status = Status(source: "tinySA Ultra", note: nil, controllable: true, tunable: true, instrument: .tinySA)
      traces.status = status
      // Max Decay shown on Trace 2, as recommended (nothing is read here: shown as a click would ask it).
      traces.decayAsked = false
      Preferences.defaults.set(true, forKey: Preferences.Key.peakHold)
      // Without the side list, whatever an earlier run left: with it the window goes no narrower than the list and
      // the picture need, and the narrowest steps would never be reached.
      Preferences.defaults.set(false, forKey: Preferences.Key.sideList)
      updatePeakHold()
      session(session, show: image)
      if let screen = Snapshot(image) { waterfallSeen(Waterfall.on(screen), at: Date()) }
      updateWaterfallButton()
      // Record as while recording (TINYSA_SCREEN_SHOWCASE_RECORDING): Stop with its time, on in its red in macOS
      // 26's look, as updateGIFControls has it.
      if environment["TINYSA_SCREEN_SHOWCASE_RECORDING"] != nil {
        recordButton.title = "Stop 0:19"
        recordButton.image = ToolbarLook.symbol("stop.fill")
        recordButton.contentTintColor = Look.danger
        if ToolbarLook.glass { recordButton.state = .on }
      }
      EditorDemo.drawInFront(window)
      ToolbarLook.drawnInFront = true
      ToolbarLook.redraw(toolbar)
      var report: [String] = []
      var failures = 0
      func say(_ line: String) {
        print(line)
        report.append(line)
      }
      func fail(_ line: String) {
        failures += 1
        say("FAIL " + line)
      }
      let gaps = Set(ToolbarPlan.gaps)
      let height = window.frame.height
      // The window's narrowest as its items have it now: wider with the Last recording link while they need it.
      var narrowest = Int(
        window.frameRect(forContentRect: NSRect(origin: .zero, size: window.contentMinSize)).width.rounded(.up))
      let widest = 1900
      func size(_ width: Int) {
        let place = NSRect(x: window.frame.minX, y: window.frame.minY, width: CGFloat(width), height: height)
        window.setFrame(place, display: false)
      }
      /// Where the room for the items begins: right of the window's buttons, or of the title's words while the
      /// toolbar shows them (`WindowTitleView`).
      func leftEdge() -> CGFloat {
        let buttons = window.standardWindowButton(.zoomButton).map { $0.convert($0.bounds, to: frame).maxX } ?? 0
        guard toolbar.visibleItems?.contains(where: { $0.itemIdentifier == .windowTitle }) == true else { return buttons }
        return titleView.convert(titleView.bounds, to: frame).minX + WindowTitleView.before
          + titleView.wordsWidth(titleView.form)
      }
      /// The items the toolbar moved out (to its » menu), the gaps it left out, and the room left of the first item.
      func laidOut() -> (out: [String], gapsOut: Int, room: CGFloat) {
        frame.layoutSubtreeIfNeeded()
        let visible = toolbar.visibleItems ?? []
        let items = toolbar.items.filter { $0.itemIdentifier != .flexibleSpace }
        let moved = items.filter { !gaps.contains($0.itemIdentifier) && !visible.contains($0) }.map(\.label)
        let gapsOut = items.filter { gaps.contains($0.itemIdentifier) && !visible.contains($0) }.count
        let first = visible.filter {
          $0.itemIdentifier != .flexibleSpace && $0.itemIdentifier != .windowTitle && !gaps.contains($0.itemIdentifier)
        }
          .compactMap { item in item.view.map { $0.convert($0.bounds, to: frame).minX } }.min()
        return (moved, gapsOut, (first ?? frame.bounds.width) - leftEdge())
      }
      func allIn() -> Bool {
        let shown = laidOut()
        return shown.out.isEmpty && shown.gapsOut == 0
      }
      /// The title bar alone, at two pixels a point.
      func titleBar() -> CGImage? {
        let bar = window.frame.height - window.contentLayoutRect.height
        return Showcase.picture(of: window).flatMap {
          $0.cropping(to: CGRect(x: 0, y: 0, width: $0.width, height: Int(bar * 2)))
        }
      }
      func picture(_ name: String) {
        guard let top = titleBar() else { return }
        Showcase.save(top, pictures.appendingPathComponent(name + ".png"))
      }
      /// The greys (0 to 255) in `view`'s place in a picture of the title bar, 4 points in from its edges: the
      /// commonest (its fill), the lightest and the darkest.
      func greys(of view: NSView, in image: CGImage) -> (fill: Int, lightest: Int, darkest: Int)? {
        let place = view.convert(view.bounds, to: frame).insetBy(dx: 4, dy: 4)
        let scale = CGFloat(image.width) / frame.bounds.width
        let top = frame.isFlipped ? place.minY : frame.bounds.height - place.maxY
        let pixels = CGRect(
          x: place.minX * scale, y: top * scale, width: place.width * scale, height: place.height * scale
        ).integral
        guard let part = image.cropping(to: pixels) else { return nil }
        let (width, height) = (part.width, part.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
          guard
            let context = CGContext(
              data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
          else { return false }
          context.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
          return true
        }
        guard drawn else { return nil }
        var counts = [Int](repeating: 0, count: 256)
        for pixel in stride(from: 0, to: bytes.count, by: 4) {
          counts[(Int(bytes[pixel]) + Int(bytes[pixel + 1]) + Int(bytes[pixel + 2])) / 3] += 1
        }
        guard let fill = counts.indices.max(by: { counts[$0] < counts[$1] }),
          let lightest = counts.lastIndex(where: { $0 > 0 }), let darkest = counts.firstIndex(where: { $0 > 0 })
        else { return nil }
        return (fill, lightest, darkest)
      }
      func name(_ fit: ToolbarFit) -> String { String(describing: fit) }

      /// The narrowest width at which `fit` leaves everything in (nil: not even at the widest; the narrowest when
      /// everything is in there too).
      func narrowestFitting(_ fit: ToolbarFit) -> Int? {
        apply(fit)
        size(widest)
        guard allIn() else { return nil }
        var fits = widest
        var low = narrowest - 1  // taken not to fit
        while fits - low > 1 {
          let middle = (fits + low) / 2
          // Come to from wider, as a window being narrowed: in macOS 26's look the toolbar puts back an item it left
          // out only with some room to spare.
          if ToolbarLook.glass {
            size(widest)
            _ = allIn()
          }
          size(middle)
          if allIn() { fits = middle } else { low = middle }
        }
        if ToolbarLook.glass {
          size(widest)
          _ = allIn()
        }
        size(fits)
        if !allIn() { fail("\(name(fit)): the search's \(fits) points don't fit after all") }
        return fits
      }

      /// Each item's width as `fit` shows it, as `itemsWidth` reckons it.
      func parts(_ fit: ToolbarFit) -> String {
        let shown = toolbarFit
        showWords(fit)
        defer { showWords(shown) }
        return toolbar.items.compactMap { item in
          let id = item.itemIdentifier
          guard id != .flexibleSpace, !gaps.contains(id) else { return nil }
          let width =
            id == .traces
            ? traces.rowWidth(together: fit >= .tracesTogether, short: fit >= .shortTraces)
            : item.view?.fittingSize.width ?? 0
          return "\(item.label) \(Int(width))"
        }.joined(separator: ", ")
      }

      func measure(_ pass: String) {
        say("\(pass): the narrowest width at which each step leaves every item and gap in")
        for fit in ToolbarFit.allCases {
          say("    (\(parts(fit)); gaps \(toolbar.items.filter { gaps.contains($0.itemIdentifier) }.count))")
          let reckoned = itemsWidth(fit) + titleBarReserve
          guard let fits = narrowestFitting(fit) else {
            say("  \(name(fit)): more than \(widest) points")
            continue
          }
          let reckons = Int(reckoned.rounded(.up))
          let line = "  \(name(fit)): from \(fits) points; reckoned \(reckons)"
          if fits == narrowest, reckons <= fits {
            say(line + " (all in at the narrowest)")
          } else if reckons < fits {
            fail(line + ": less, so the toolbar leaves things out before the next step is taken")
          } else if reckons > fits + (ToolbarLook.glass ? 12 : 4) {
            fail(line + ": more, so room is left empty")
          } else {
            say(line)
          }
        }
      }

      func sweep(_ pass: String, _ widths: [Int], narrowing: Bool) {
        var last: ToolbarFit?
        var since = widths[0]
        var rooms: [CGFloat] = []
        func close(_ fit: ToolbarFit, to end: Int) {
          let range = narrowing ? "\(end)–\(since)" : "\(since)–\(end)"
          say("  \(name(fit)): \(range) points, room left beside the items \(Int(rooms.min() ?? 0))–\(Int(rooms.max() ?? 0))")
          if narrowing { picture("\(pass)-\(String(format: "%02d", fit.rawValue))-\(name(fit))-narrowest-\(end)") }
        }
        say("\(pass): \(narrowing ? "narrowing" : "widening"), \(widths.first!) to \(widths.last!) points")
        for (i, width) in widths.enumerated() {
          size(width)
          fitToolbar()
          // A steady width keeps its step: fitted again where the step just changed, and at every eighth width, the
          // step stays.
          if last != toolbarFit || i % 8 == 0 {
            let fitted = toolbarFit
            fitToolbar()
            fitToolbar()
            if toolbarFit != fitted {
              fail("\(pass) at \(width) points: fitted again, \(name(fitted)) became \(name(toolbarFit))")
            }
          }
          let (moved, gapsOut, room) = laidOut()
          if !moved.isEmpty || gapsOut > 0 {
            fail(
              "\(pass) at \(width) points, \(name(toolbarFit)): "
                + (moved.isEmpty ? "" : moved.joined(separator: ", ") + " moved out; ") + "\(gapsOut) gaps left out")
          }
          if let last, last != toolbarFit {
            if narrowing ? toolbarFit < last : toolbarFit > last {
              fail("\(pass) at \(width) points: back from \(name(last)) to \(name(toolbarFit))")
            }
            if abs(toolbarFit.rawValue - last.rawValue) > 1 {
              say("  (\(name(last)) to \(name(toolbarFit)) at \(width) points: the steps between change nothing here)")
            }
            if narrowing {  // the step before at its narrowest, then back to this width as it was
              let now = toolbarFit
              size(widths[i - 1])
              apply(last)
              close(last, to: widths[i - 1])
              size(width)
              apply(now)
            } else {
              close(last, to: widths[i - 1])
            }
            since = width
            rooms = []
          }
          if narrowing, last != toolbarFit {
            picture("\(pass)-\(String(format: "%02d", toolbarFit.rawValue))-\(name(toolbarFit))-widest-\(width)")
          }
          last = toolbarFit
          rooms.append(room)
        }
        if let last { close(last, to: widths.last!) }
      }

      say("The title bar from \(widest) points to the narrowest, the window drawn, never shown")
      size(widest)  // laid out once first: until then the pointer's, pen's and Waterfall's buttons measure wider
      fitToolbar()
      _ = laidOut()
      // The window's narrowest as fitted now: in macOS 26's look the items' own narrowest is more than 480 points.
      narrowest = Int(
        window.frameRect(forContentRect: NSRect(origin: .zero, size: window.contentMinSize)).width.rounded(.up))
      var down = Array(stride(from: widest, through: narrowest, by: -1))
      for pass in ["no-link", "link"] {
        if pass == "link" {
          showLastGIF(out.appendingPathComponent("tinySA 2026-12-01 at 09.41.07.gif"))
          // Last recording as while a GIF is saved (TINYSA_SCREEN_SHOWCASE_SAVING): its words in the picture's place.
          if environment["TINYSA_SCREEN_SHOWCASE_SAVING"] != nil { makingChanged("Saving…") }
          size(widest)
          fitToolbar()
          narrowest = Int(
            window.frameRect(forContentRect: NSRect(origin: .zero, size: window.contentMinSize)).width.rounded(.up))
          down = Array(stride(from: widest, through: narrowest, by: -1))
          say("With the Last recording link, the window's narrowest: \(narrowest) points")
        }
        measure(pass)
        sweep(pass, down, narrowing: true)
        sweep(pass, down.reversed(), narrowing: false)
      }
      // The outlined buttons' looks at 1,600 points: Reset with the mouse over it, then pressed; Peaks on, with the mouse
      // over it.
      size(widest)
      fitToolbar()
      if let reset = resetButton.superview as? OutlinedToolbarItem, let peaks = peaksButton.superview as? OutlinedToolbarItem,
        let event = NSEvent.enterExitEvent(
          with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
          context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)
      {
        picture("look-0-plain")
        let plain = reset.fill
        reset.mouseEntered(with: event)
        peaks.mouseEntered(with: event)
        picture("look-1-hover")
        resetButton.highlight(true)
        picture("look-2-pressed")
        resetButton.highlight(false)
        reset.mouseExited(with: event)
        peaks.mouseExited(with: event)
        // A press shows a moment after the mouse is let go: over before the pictures that follow.
        RunLoop.current.run(until: Date().addingTimeInterval(ToolbarButton.shortestPress + 0.05))
        say(
          "Looks: plain fill \(plain), after the press \(reset.fill); hover and press pictured (Peaks on "
            + "\(peaksButton.state == .on))")
        if plain != 0 || reset.fill != 0 { fail("Reset filled with the mouse away from it, unpressed") }
        // Max Decay: on, the mouse over it, pressed; then off, and off with the mouse over it; then dimmed while a
        // program holds the tinySA. Each fill as `OutlinedToolbarItem` draws it.
        if let decay = traces.decayButton.superview as? OutlinedToolbarItem {
          var fills: [String: CGFloat] = [:]
          func look(_ name: String) {
            decay.needsDisplay = true
            picture("look-5-decay-\(name)")
            fills[name] = decay.fill
          }
          look("on")
          decay.mouseEntered(with: event)
          look("on-hover")
          traces.decayButton.highlight(true)
          look("pressed")
          traces.decayButton.highlight(false)
          RunLoop.current.run(until: Date().addingTimeInterval(ToolbarButton.shortestPress + 0.05))
          traces.decayAsked = true
          look("off-hover")
          decay.mouseExited(with: event)
          look("off")
          let unlocked = traces.locked
          traces.locked = { "A program is using the tinySA" }
          traces.decayAsked = nil
          look("dimmed")
          let dimmed = !traces.decayButton.isEnabled
          traces.locked = unlocked
          traces.decayAsked = false
          let said = fills.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
          say("Max Decay's fills: \(said); dimmed while a program holds the tinySA: \(dimmed)")
          if !(fills["pressed"]! > fills["on-hover"]! && fills["on-hover"]! > fills["on"]!
            && fills["on"]! > fills["off-hover"]! && fills["off-hover"]! > fills["off"]!)
          {
            fail("Max Decay's fills don't tell pressed, on, the mouse over it and off apart")
          }
          if !dimmed { fail("Max Decay usable while a program holds the tinySA") }
        }
      }
      // Dimmed symbols seen, fainter and not darker: Waterfall's on while it can't be used (a program has the tinySA),
      // its symbol apart from its button's fill, in dark and light; and the Pointer's symbol fainter behind another
      // window than in front. (Tinted over the symbol's own black, the Waterfall's vanished in dark, and in light no
      // symbol dimmed at all.)
      let appearance = NSApp.appearance
      let waterfallWas = (state: waterfallButton.state, enabled: waterfallButton.isEnabled)
      waterfallButton.state = .on
      waterfallButton.isEnabled = false
      // In macOS 26's look the system draws the segments, dimmed and behind as it draws every toolbar's: not checked.
      let looks: [(NSAppearance.Name, String)] = ToolbarLook.glass ? [] : [(.darkAqua, "dark"), (.aqua, "light")]
      for (look, name) in looks {
        NSApp.appearance = NSAppearance(named: look)
        ToolbarLook.drawnInFront = true
        ToolbarLook.redraw(toolbar)
        let front = titleBar()
        ToolbarLook.drawnInFront = false
        ToolbarLook.redraw(toolbar)
        let behind = titleBar()
        guard let front, let behind, let waterfall = greys(of: waterfallButton, in: front),
          let pointerFront = greys(of: pointerButton, in: front),
          let pointerBehind = greys(of: pointerButton, in: behind)
        else {
          fail("\(name): the title bar not pictured")
          continue
        }
        Showcase.save(front, pictures.appendingPathComponent("look-3-\(name)-front.png"))
        Showcase.save(behind, pictures.appendingPathComponent("look-4-\(name)-behind.png"))
        let dark = name == "dark"
        let apart = dark ? waterfall.lightest - waterfall.fill : waterfall.fill - waterfall.darkest
        let fainter =
          dark ? pointerFront.lightest - pointerBehind.lightest : pointerBehind.darkest - pointerFront.darkest
        say(
          "Dimmed, \(name): Waterfall on and out of reach, its symbol \(apart) greys from its fill \(waterfall.fill); "
            + "the Pointer's \(fainter) greys fainter behind")
        if apart < 25 { fail("\(name): Waterfall's symbol, on and out of reach, hardly shows (\(apart) greys)") }
        if fainter < 25 { fail("\(name): the Pointer's symbol hardly dims behind another window (\(fainter) greys)") }
      }
      // In macOS 26's look: a click in the middle of each group goes to its control (on a macOS 27 beta one app's
      // toolbar item views were reported to get no clicks).
      size(widest)
      fitToolbar()
      frame.layoutSubtreeIfNeeded()
      for item in toolbar.items {
        guard let group = item.view as? GlassSegments else { continue }
        let middle = group.convert(NSPoint(x: group.bounds.midX, y: group.bounds.midY), to: frame.superview)
        if frame.hitTest(middle) !== group { fail("\(item.label): a click in its middle doesn't reach it") }
      }
      NSApp.appearance = appearance
      ToolbarLook.drawnInFront = true
      waterfallButton.state = waterfallWas.state
      waterfallButton.isEnabled = waterfallWas.enabled
      ToolbarLook.redraw(toolbar)
      // The window no narrower than its items fit at their narrowest; and should they need more room than measured
      // here (a title bar wider on another macOS), the window's narrowest grows with them.
      let last = ToolbarFit.allCases[ToolbarFit.allCases.count - 1]
      let needed = Int((itemsWidth(last) + titleBarReserve).rounded(.up))
      say("The window's narrowest: \(narrowest) points; its items at their narrowest need \(needed)")
      if needed > narrowest {
        fail("the window goes narrower than its items fit: \(narrowest) points, \(needed) needed")
      }
      let kept = titleBarReserve
      titleBarReserve = 160
      fitToolbar()
      let grown = Int(window.contentMinSize.width.rounded(.up))
      let wanted = Int((itemsWidth(last) + 160).rounded(.up))
      titleBarReserve = kept
      fitToolbar()
      let back = Int(window.contentMinSize.width.rounded(.up))
      say(
        "A wider title bar's (reserve 160): the window's narrowest \(grown) points, \(wanted) needed; then \(back) "
          + "again")
      if grown < wanted || back != narrowest { fail("the window's narrowest doesn't follow its items") }
      say(failures == 0 ? "All passed." : "\(failures) FAIL lines.")
      try? report.joined(separator: "\n").appending("\n").write(
        to: pictures.appendingPathComponent("toolbar.txt"), atomically: true, encoding: .utf8)
      exit(failures == 0 ? 0 : 1)
    }
  }
#endif
