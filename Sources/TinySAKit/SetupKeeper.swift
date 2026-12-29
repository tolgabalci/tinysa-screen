import Foundation
import os

/// The analyzer's set-up (`AnalyzerSetup`): read from its console and its screen, and put as recommended on request
/// (Reset, a program's work) or as it's found (Trace 1). What it last read is kept, followed from the commands sent
/// through tinySA Screen since, and read again once it may have changed another way (the analyzer's own menu used, a
/// new connection). Its work waits for the analyzer: not on the main thread.
public final class SetupKeeper: ExternalGainSource, @unchecked Sendable {
  private let session: Session
  private let lock = NSLock()
  private var current = AnalyzerSetup.State()
  private var stale = true
  /// When a set-up's read last got no answer.
  private var readFailed: Date?
  /// The last span read that wasn't zero span: what Reset puts back in its place.
  private var lastSpan: SweepRange?
  /// When SUBTRACT was last undone by tinySA Screen itself (`trace 1 subtract N`): the tinySA doesn't draw its panel
  /// again at once, so a "Norm." read soon after is the panel from before.
  private var subtractToggled: Date?
  /// Counts the commands followed: a read that began before some came is older than what they left.
  private var generation = 0
  /// Counts the spans set: readings asked for before one are the span before's (`spanSet`).
  private var spansSet = 0
  /// When the latest read was made: the session's own span, set or read after it, is newer.
  private var readAt = Date.distantPast
  /// One set-up at a time: a program's and Reset's, say.
  private let working = NSLock()
  /// A session opening's read of the screen's panel, still under way in the background (`readBetweenSweeps`): what
  /// needs the panel waits for it (`waitForThePanel`).
  private let panelReading = DispatchGroup()
  /// The commands followed since that read was kept, nil when none is under way: what they did to the panel is done to
  /// the panel as it lands (`AnalyzerSetup.assuming`).
  private var followedSincePanelRead: [String]?
  /// Trace 1 frozen or not, told from the window's pictures; its own lock, as each picture is looked at under it.
  private var watch = FreezeWatch()
  private let watchLock = NSLock()

  /// Told of each change of what's known, on the thread it changed on.
  public var onChange: ((AnalyzerSetup.State) -> Void)?
  /// Told when commands changed the set-up in a way not followed from them: it's worth reading again.
  public var onMayHaveChanged: (() -> Void)?
  /// Told of each span set, which leaves the resolution bandwidth and the sweep's time unknown, and of a whole read
  /// whose sweep time may be the analyzer's estimate (`mayBeEstimate`): worth `readReadings`.
  public var onReadingsLost: (() -> Void)?
  /// Told when a read or a set-up was put off, the analyzer waiting on its screen (`waitingScreen`), on the thread it
  /// was asked on: it's worth reading once the graph is back.
  public var onPutOff: (() -> Void)?
  /// Told of each list of the markers a read got (`marker`'s reply), with when the read began and the span it read, on
  /// the thread it read on: a press on the window's graph goes by it too (`KnownMarkers`).
  public var onMarkerList: ((_ reply: String, _ asked: Date, _ span: SweepRange?) -> Void)?
  /// Whether the recommended set-up hides Max Decay's trace now (`AnalyzerTraces.hidesDecay`: peaks kept for under a
  /// minute), as the app's settings have it: for a program's set-up, and what each read logs as differing. Asked on the
  /// thread that sets up or reads. The window gives its own to its set-ups.
  public var hidesDecay: () -> Bool = { false }
  /// The trace the analyzer's own markers hold their peaks on now (`AnalyzerMarkers.holdTrace`), or nil: what each read
  /// logs as differing leaves it out, and Max Decay's trace follows it.
  public var keptTrace: () -> Int? = { nil }

  /// Its reads and set-ups, in the Mac's log (category "setup").
  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "setup")

  public init(session: Session) {
    self.session = session
    activeMarker = ActiveMarker(session: session)
  }

  /// The tinySA left with a marker chosen once its last one is off (`ActiveMarker`), told of the app's own commands as
  /// they're followed. The window does it at a good moment (`mendsLater`); the command line alone, with the set-up.
  public let activeMarker: ActiveMarker
  public var mendsLater = false

  /// What was last read, followed since.
  /// The tinySA's External gain as last read (`ext_gain`, or the panel's "Gain:"): the input warnings' (`InputWatch`).
  public var externalGain: Double? { lock.locked { current.externalGain } }

  public var state: AnalyzerSetup.State {
    var state = lock.locked { current }
    state.referenceManaged = managesReference()
    return state
  }

  /// Whether the app manages the reference level now (`AnalyzerSetup.State.referenceManaged`): asked as the set-up is
  /// told or read.
  public var managesReference: @Sendable () -> Bool = { false }

  /// Whether it may have changed since it was read: read again before it's relied on.
  public var isStale: Bool { lock.locked { stale } }

  /// It may have changed: the analyzer's menu was used, a program sent it commands, it was found again.
  public func mayHaveChanged() {
    lock.locked {
      stale = true
      generation += 1  // a read under way already: read again, not taken for what's there now
    }
  }

  /// The waterfall as a picture of the graph shows it (the window's own pictures, each): kept, so a set-up doesn't
  /// press it from what it was before (the Waterfall button pressed meanwhile).
  public func waterfallSeen(_ waterfall: Waterfall) {
    let changed = lock.locked { () -> AnalyzerSetup.State? in
      guard current.traces != nil, current.waterfall != waterfall else { return nil }
      current.waterfall = waterfall
      return current
    }
    if let changed { onChange?(changed) }
  }

  /// The span the screen's labels show, as the window's peak hold last read them (START and STOP), and since when.
  private var labelSpan: (start: Int64, stop: Int64)?
  private var labelSpanSince = Date.distantPast

  /// The screen's labels read (the window's peak hold): SHIFT FREQ told from them against the span swept, as the
  /// console gives it unshifted (`AnalyzerSetup.frequencyShift`). Only a span read after the labels changed tells a
  /// shift: against one read before, the same width moved is as likely another center set on the tinySA itself, and a
  /// shift that wasn't there was told until a span was set from the app (up to 1.9.0). So then the set-up is worth
  /// reading again, and that read tells (`shiftRead`).
  public func labelsSeen(start: Int64, stop: Int64) {
    let (changed, ask) = lock.locked { () -> (AnalyzerSetup.State?, Bool) in
      guard labelSpan.map({ $0.start != start || $0.stop != stop }) ?? true else { return (nil, false) }
      labelSpan = (start, stop)
      labelSpanSince = Date()
      let shift = Self.shift(shown: labelSpan, swept: current.span)
      guard current.traces != nil, shift != current.frequencyShift else { return (nil, false) }
      if shift != nil {
        stale = true
        return (nil, true)
      }
      current.frequencyShift = nil
      return (current, false)
    }
    if ask { onMayHaveChanged?() }
    guard let changed else { return }
    Self.log.notice("setup: no frequency shift, told from the labels")
    onChange?(changed)
  }

  /// SHIFT FREQ as a read of the span swept (`swept`, the read begun at `began`) tells it from the labels, `shown`
  /// `since` then, and whether it's worth reading again: the labels changed while it read, so the span may have too.
  /// Labels that haven't changed since the read before (`known`), or that still show the span known before, though the
  /// span swept has changed, are the span before's, not read again yet: the shift stays as it was known, and the labels
  /// to come tell (`labelsSeen`).
  static func shiftRead(
    shown: (start: Int64, stop: Int64)?, since: Date, swept: SweepRange?, began: Date,
    known: (span: SweepRange?, shift: Int64?, at: Date)
  ) -> (shift: Int64?, again: Bool) {
    let told = shift(shown: shown, swept: swept)
    guard let told, told != known.shift else { return (told, false) }
    if since >= began { return (known.shift, true) }
    if let before = known.span, swept != before,
      since <= known.at || shown.map({ shows($0, before, shiftedBy: known.shift ?? 0) }) == true
    {
      return (known.shift, false)
    }
    return (told, false)
  }

  /// Whether the labels show `span` moved by `shift`, as near as they're read.
  private static func shows(_ shown: (start: Int64, stop: Int64), _ span: SweepRange, shiftedBy shift: Int64) -> Bool {
    let tolerance = max(1_000, (span.stop - span.start) / 1_000)
    return abs(shown.start - span.start - shift) <= tolerance && abs(shown.stop - span.stop - shift) <= tolerance
  }

  static func shift(shown: (start: Int64, stop: Int64)?, swept: SweepRange?) -> Int64? {
    guard let shown, let swept else { return nil }
    return AnalyzerSetup.frequencyShift(shown: shown, swept: swept)
  }

  /// A picture of the graph with nothing over it (no menu, no keypad), drawn at `time`: Trace 1 frozen or not, told
  /// from it and the ones before it (`FreezeWatch`) while Trace 1 should be live and the analyzer sweeps.
  public func traceSeen(_ screen: Snapshot, at time: Date) {
    // What's known and since when. While it may have changed (not read again yet), a trace seen to move is live whatever
    // its CALC, but one that stays put may be a hold set meanwhile: frozen waits for the read.
    let (known, seen, fresh) = lock.locked { (current, generation, !stale) }
    let one = known.traces?[1]
    let judged =
      one.map { $0.on && $0.mode == .live } == true && known.paused != true
      && known.panel?.paused != true && known.panel?.armed != true && known.panel?.subtract != true
      && known.zeroSpan != true && known.output != true
    let verdict = watchLock.locked { () -> Bool? in
      guard judged else {
        watch.reset()
        return nil
      }
      let verdict = watch.seen(screen, at: time)
      if verdict == true, !fresh {
        watch.reset()  // told again once it's read
        return nil
      }
      return verdict
    }
    guard let verdict else { return }
    var dropped = false
    let changed = lock.locked { () -> AnalyzerSetup.State? in
      // A command followed while judging (Reset unfreezing it): judged again from the pictures after it.
      guard generation == seen else {
        dropped = true
        return nil
      }
      guard current.traces != nil, current.traceOneFrozen != verdict else { return nil }
      current.traceOneFrozen = verdict
      return current
    }
    if dropped { watchLock.locked { watch.reset() } }  // the watch keeps its verdict: it would never tell it again
    guard let changed else { return }
    Self.log.notice("setup: Trace 1 \(verdict ? "frozen" : "live", privacy: .public), seen from the pictures")
    onChange?(changed)
  }

  #if DEBUG
    /// What's known, as a read would leave it, and whether it may have changed since (the tests).
    func know(_ state: AnalyzerSetup.State, stale: Bool) {
      lock.locked {
        let held = current.referenceHeld
        let attenuation = current.attenuationHeld
        current = state
        current.referenceHeld = state.referenceHeld || held  // the app's own hold, as a read keeps it
        current.attenuationHeld = state.attenuationHeld || attenuation
        self.stale = stale
      }
    }
  #endif

  /// The readings alone (`rbw`, `sweeptime`, `ext_gain`, the values in use), as the panel shows they changed: each sent
  /// as a sweep's drawing begins, so none cuts a sweep (a whole set-up read pauses the live screen), or as they come
  /// while nothing is drawn (paused, a trigger armed), when there's no sweep to cut. Nil when the analyzer didn't answer
  /// or waits on its screen.
  @discardableResult
  public func readReadings(for why: String) -> AnalyzerSetup.Readings? {
    guard !putOff("readings read", for: why) else { return nil }
    let asked = lock.locked { spansSet }
    let lines = ["rbw", "sweeptime", "ext_gain"]
    let drawing = session.pictureCame.map { Date().timeIntervalSince($0) < 1.5 } ?? false
    // A read of the app's own: a click or a value typed for a keypad never waits behind it (bench, 2026-12-15: in zero
    // span `ext_gain`'s reply was lost among the drawings, and the clicks waited 12 s for its time to run out).
    guard
      case .success(let run) = session.console(lines, timeout: 15, keepGoing: true, reads: drawing, givesWay: drawing),
      run.sent.count == lines.count
    else {
      Self.log.notice("setup: readings (\(why, privacy: .public)): not read, asked again later")
      return nil
    }
    let replies = run.sent.map(\.reply)
    let readings = AnalyzerSetup.Readings(
      rbw: AnalyzerSetup.value(in: replies[0], unit: "Hz"), sweepTime: AnalyzerSetup.value(in: replies[1], unit: "s"),
      externalGain: AnalyzerSetup.value(in: replies[2], unit: ""))
    guard merge(readings, from: "the console (\(why))", asked: asked) else {
      Self.log.notice("setup: readings (\(why, privacy: .public)): a span set meanwhile, asked again later")
      return nil
    }
    return readings
  }

  /// A span set by the app or a program (`Session.spanSet`), on any thread: AUTO's resolution bandwidth and the sweep's
  /// time follow it, so the span before's aren't said for it, and they're worth reading again. Up to 1.9.0 only a
  /// `sweep` typed at the console did this. After the Band menu, Custom Span or a program's `sweep`, the panel's change
  /// alone had them read again, and not for 30 s (`PanelRereads.quiet`) when a read under way as the span was set
  /// ended after it, with what was known.
  public func spanSet() {
    let changed = lock.locked { () -> AnalyzerSetup.State? in
      spansSet += 1
      generation += 1  // a whole read under way: made again, not taken for what's there now
      guard current.rbw != nil || current.sweepTime != nil else { return nil }
      current.rbw = nil
      current.sweepTime = nil
      return current
    }
    if let changed { onChange?(changed) }
    onReadingsLost?()  // told of each span: a read under way for the one before isn't kept
  }

  /// The panel's readings from a picture (`AnalyzerSetup.readings`), where the console can't be asked: a feeder's or a
  /// program's pictures. Each one read takes the place of what was known.
  public func panelRead(_ readings: AnalyzerSetup.Readings) { merge(readings, from: "the panel") }

  /// The measurement running (nil for none) as the panel says it once a menu has closed (`MeasureWatch`): a read's own
  /// picture can be from before the tinySA drew the panel again.
  public func measurementRead(_ name: String?) {
    let changed = lock.locked { () -> AnalyzerSetup.State? in
      guard let panel = current.panel, panel.measurement != name else { return nil }
      current.panel?.measurement = name
      return current
    }
    if let changed { onChange?(changed) }
  }

  /// How many spans were set when readings are asked for (`merge`): the tests.
  var spansSetSoFar: Int { lock.locked { spansSet } }

  /// The readings kept, unless a span was set since they were asked for (`asked`, as `spansSet` was then): they may be
  /// the span before's. False: not kept.
  @discardableResult
  func merge(_ readings: AnalyzerSetup.Readings, from source: String, asked: Int? = nil) -> Bool {
    var late = false
    let changed = lock.locked { () -> AnalyzerSetup.State? in
      guard asked == nil || asked == spansSet else {
        late = true
        return nil
      }
      var after = current
      if let rbw = readings.rbw { after.rbw = rbw }
      if let sweepTime = readings.sweepTime { after.sweepTime = sweepTime }
      if let gain = readings.externalGain { after.externalGain = gain }
      guard after != current else { return nil }
      current = after
      return current
    }
    guard !late else { return false }
    guard let changed else { return true }
    Self.log.notice(
      "setup: from \(source, privacy: .public), RBW \(changed.rbw.map { "\($0)" } ?? "?", privacy: .public) Hz, sweep \(changed.sweepTime.map { "\($0)" } ?? "?", privacy: .public) s, external gain \(changed.externalGain.map { "\($0)" } ?? "?", privacy: .public) dB")
    onChange?(changed)
    return true
  }

  /// The analyzer is gone: nothing is known of it.
  public func forget() {
    watchLock.locked { watch.reset() }
    let (changed, fresh) = lock.locked { () -> (Bool, AnalyzerSetup.State) in
      stale = true
      readFailed = nil  // another analyzer, or the same one again: asked afresh
      // The app's own hold stays marked: a level it held as the analyzer went is picked up again with it.
      var fresh = AnalyzerSetup.State()
      fresh.referenceHeld = current.referenceHeld
      fresh.attenuationHeld = current.attenuationHeld
      defer { current = fresh }
      return (current != fresh, fresh)
    }
    if changed { onChange?(fresh) }
  }

  /// What a command that may change the set-up does to what's known: followed (`AnalyzerSetup.assuming` applies it),
  /// nothing the set-up keeps, or the set-up read again before it's relied on.
  public enum Following: Equatable, Sendable { case known, nothingKept, readAgain }

  public static func following(_ line: String, ours: Bool) -> Following {
    let words = line.split(separator: " ").map { $0.lowercased() }
    switch words.first {
    case "trace" where words.count == 4 && words[1] == "1" && words[2] == "subtract":
      return ours ? .known : .readAgain
    // `attenuate auto` always leaves AUTO on, and the set-up's own pair is followed: a session's set-up doesn't read the
    // analyzer, so it works from these. A program's `attenuate N` leaves AUTO on when AUTO is at N already, so it's read
    // again.
    case "attenuate" where words.count == 2:
      return ours || words[1] == "auto" ? .known : .readAgain
    case "trace" where words.count == 4 && Int(words[1]) != nil && ["view", "freeze"].contains(words[2]),
      "calc" where words.count == 3 && Int(words[1]) != nil,
      "marker" where words.count == 3 && ["on", "off"].contains(words[2]),
      // Two plain numbers only: `sweep cw 915000000`, `sweep center …` or `sweep 902M 928M` aren't followed.
      "sweep" where words.count >= 3 && Int64(words[1]) != nil && Int64(words[2]) != nil,
      "measure" where words == ["measure", "off"],
      "ext_gain" where words.count == 2 && Double(words[1]) != nil,
      "trigger" where words == ["trigger", "auto"],
      // `trace reflevel auto` turns AUTO on, a level turns it off (firmware v1.4-333's user_set_reflevel).
      "trace" where words == ["trace", "dbm"] || (words.count == 3 && words[1] == "reflevel"):
      return .known
    case "marker" where words.count == 3 && ["tracking", "trace", "delta"].contains(words[2]):
      return .nothingKept
    default:
      return .readAgain
    }
  }

  /// The app's reference level hold (`ReferenceHold`) began or ended: a level it set by hand that counts as AUTO for
  /// Ref Level: Auto.
  public func referenceHeld(_ held: Bool) {
    let changed = lock.locked { () -> AnalyzerSetup.State? in
      guard current.referenceHeld != held else { return nil }
      current.referenceHeld = held
      return current
    }
    if let changed { onChange?(changed) }
  }

  /// The app's attenuation hold (`AttenuationHold`) began or ended: an attenuation it set by hand that counts as AUTO
  /// for Attenuation: Auto.
  public func attenuationHeld(_ held: Bool) {
    let changed = lock.locked { () -> AnalyzerSetup.State? in
      guard current.attenuationHeld != held else { return nil }
      current.attenuationHeld = held
      return current
    }
    if let changed { onChange?(changed) }
  }

  /// Commands that went to the analyzer (the app's own, `ours`, or a program's): what each is known to do followed
  /// (traces shown and their calculations, markers on and off, a span set, the app's own SUBTRACT undone), and the
  /// set-up read again before it's relied on when one changed it another way (MEASURE, a menu pressed, a program's
  /// SUBTRACT).
  public func followed(_ commands: [String], ours: Bool = false) {
    if ours, Set(AnalyzerMarkers.off).isSubset(of: commands) { activeMarker.lastOff() }
    let changing = commands.filter(AnalyzerSetup.mayChange)
    guard !changing.isEmpty else { return }
    var known: [String] = []
    var unfollowed = false
    for line in changing {
      switch Self.following(line, ours: ours) {
      case .known: known.append(line)
      case .nothingKept: continue
      case .readAgain: unfollowed = true
      }
    }
    // Trace 1 frozen or unfrozen: judged again from the pictures that follow, not from those before.
    if known.contains(where: { $0.lowercased().hasPrefix("trace 1 freeze") }) { watchLock.locked { watch.reset() } }
    var readingsLost = false
    let changed = lock.locked { () -> AnalyzerSetup.State? in
      generation += 1
      followedSincePanelRead?.append(contentsOf: known)
      if known.contains(where: { $0.lowercased().hasPrefix("trace 1 subtract") }) { subtractToggled = Date() }
      if unfollowed { stale = true }
      guard current.traces != nil else { return nil }
      let after = AnalyzerSetup.assuming(current, after: known)
      // A span set: the resolution bandwidth and the sweep's time it leaves are read again.
      readingsLost = known.contains { $0.lowercased().hasPrefix("sweep ") } && after.rbw == nil && after.sweepTime == nil
      if readingsLost { spansSet += 1 }
      if let span = after.span, after.zeroSpan == false { lastSpan = span }
      guard after != current else { return nil }
      current = after
      return current
    }
    if let changed { onChange?(changed) }
    if unfollowed { onMayHaveChanged?() }
    if readingsLost { onReadingsLost?() }
  }

  /// The span the analyzer sweeps as last known: the set-up's as read, or the session's own where it's newer (the Band
  /// menu, Custom Span, a program's `sweep`). The set-up's alone still said the span of the launch's read after a band
  /// was chosen, and the Band menu checked that band while the screen's labels went unread (1.8.0).
  public var span: SweepRange? { withSessionSpan(state).span }

  /// `state` with the session's own span where it's newer (set by the Band menu, Custom Span, a program's `sweep` or a
  /// recording with a span of its own, after the read).
  private func withSessionSpan(_ state: AnalyzerSetup.State) -> AnalyzerSetup.State {
    guard let known = session.spanRead, known.at > lock.locked({ readAt }) else { return state }
    var state = state
    state.span = known.span
    if known.span.start != known.span.stop { lock.locked { lastSpan = known.span } }
    return state
  }

  /// The set-up read now: the console's replies, and the screen's panel and waterfall from a picture drawn at
  /// `since` or later (the `nth` such picture: the second is a whole sweep after `since`, its panel drawn again),
  /// waiting for it up to `wait` seconds; else one captured now. Nil when the analyzer didn't answer, or when it waits
  /// on its screen (put off, `onPutOff` told; with `putOffWhileScreenWaits` false, sent all the same). `why`: what
  /// asked for it, in the log.
  @discardableResult
  public func read(
    pictureSince since: Date = .distantPast, nth: Int = 1, wait: TimeInterval = 3, putOffWhileScreenWaits: Bool = true,
    for why: String = "asked"
  ) -> AnalyzerSetup.State? {
    guard !putOffWhileScreenWaits || !putOff("setup read", for: why) else { return nil }
    // Commands followed while it read: what they left is newer than the read, so it reads once more (a set-up then
    // goes by what they left, not by what was before them).
    guard let first = readOnce(pictureSince: since, nth: nth, wait: wait, for: why) else { return nil }
    guard first.discarded else { return first.state }
    return readOnce(pictureSince: Date(), nth: 1, wait: wait, for: why)?.state
  }

  /// The set-up read the way programs' reads go (`Session.console`): over the live screen each command is sent as a
  /// sweep's drawing begins, so none cuts a sweep short (`read` pauses the live screen and sends them as they come). A
  /// sweep a command, so slower: for the command line alone, before a program's session does its work. It returns
  /// once the console has answered, and the screen's panel is read after in the background (`waitForThePanel`): a
  /// program's session waited for it to open, and Vision's first read in a fresh program took minutes on a busy Mac.
  public func readBetweenSweeps(for why: String = "a session opening") -> AnalyzerSetup.State? {
    // Refused, or held until it closes: read once its program has closed it.
    guard !putOff("setup read", for: why) else { return nil }
    let session = session
    // Sweeps being drawn (a picture a moment ago, over the live screen): sent between them. None (a trigger armed, the
    // signal generator, paused): as `read` sends them, cutting nothing, rather than waiting for a sweep that won't come.
    let drawing = session.pictureCame.map { Date().timeIntervalSince($0) < 1.5 } ?? false
    let between: ([String]) -> Result<[String], AnalyzerError> = { lines in
      switch session.console(lines, timeout: 30, keepGoing: true, reads: true) {
      case .success(let run) where run.sent.count == lines.count: return .success(run.sent.map(\.reply))
      case .success: return .failure(.failed("The tinySA didn't answer."))
      case .failure(let error): return .failure(error)
      }
    }
    let via = drawing ? between : nil
    guard let first = readOnce(pictureSince: .distantPast, nth: 1, wait: 3, via: via, panelLater: true, for: why)
    else { return nil }
    guard first.discarded else { return first.state }
    // Commands came meanwhile.
    return readOnce(pictureSince: Date(), nth: 1, wait: 3, via: via, panelLater: true, for: why)?.state
  }

  /// Waits for a session opening's panel read still under way (`readBetweenSweeps`), so what's known has the panel
  /// that read's picture showed. At once when none is.
  public func waitForThePanel() { panelReading.wait() }

  /// What the analyzer's latest picture shows where it waits for a touch, its sweep stopped (`ScreenState.isKeypad`): a
  /// keypad, a file it couldn't show, or a screen with no graph on it (CONFIG › VERSION). Nil on the graph, beside a
  /// menu, and with no picture. The commands a read and a set-up send run in the sweep, so they get no answer there:
  /// the session holds the window's until the screen closes (30 s at most, then they're taken back), and the firmware
  /// refuses a program's or holds it 20 s.
  func waitingScreen() -> ScreenState? {
    guard let latest = session.recorder.latestSnapshot() else { return nil }
    let state = ScreenState.of(latest.snapshot, tinySA: session.status.instrument != .nanoVNA)
    return state.isKeypad ? state : nil
  }

  /// A keypad, or another screen where the analyzer waits, on its latest picture (`waitingScreen`).
  var keypadShown: Bool { waitingScreen() != nil }

  /// Whether a read or a set-up (`what`) asked for `why` is put off, the analyzer waiting on its screen
  /// (`waitingScreen`): said in the log, and told (`onPutOff`), so the window makes it once the graph is back. Just
  /// found, the analyzer's first picture can come a moment after its status: waited for up to a second.
  private func putOff(_ what: String, for why: String) -> Bool {
    let deadline = Date().addingTimeInterval(1)
    while session.recorder.latestSnapshot() == nil, session.status.note == nil, Date() < deadline {
      Thread.sleep(forTimeInterval: 0.02)
    }
    guard let screen = waitingScreen() else { return false }
    let shown =
      switch screen {
      case .other: "a screen with no graph"
      case .fileError: "a file it couldn't show"
      default: "a keypad"
      }
    Self.log.notice(
      "\(what, privacy: .public) (\(why, privacy: .public)): put off, \(shown, privacy: .public) on the tinySA's screen")
    onPutOff?()
    return true
  }

  /// A read got no answer in the last minute: a program's session isn't set up by reading meanwhile (each try would
  /// cut a sweep of its work).
  public var readFailedLately: Bool { lock.locked { readFailed.map { Date().timeIntervalSince($0) < 60 } ?? false } }

  private func readOnce(
    pictureSince since: Date, nth: Int, wait: TimeInterval,
    via: (([String]) -> Result<[String], AnalyzerError>)? = nil, panelLater: Bool = false, for why: String
  ) -> (state: AnalyzerSetup.State, discarded: Bool)? {
    let began = (time: Date(), generation: lock.locked { generation })
    // A program's read, a sweep a command, leaves out the readings (RBW, sweep time, external gain), which only the
    // window shows: they'd cost a session three sweeps as it opens.
    let asked = via.map { $0(AnalyzerSetup.readWithoutReadings) } ?? send(AnalyzerSetup.read)
    guard case .success(let replies) = asked, var state = AnalyzerSetup.state(from: replies) else {
      // No answer (not a keypad's refusal, which its program can close): a program's set-ups don't read again for a
      // minute, each try cutting a sweep of its work.
      let refused = (try? asked.get())?.contains { $0.lowercased().contains("keypad active") } == true
      if !refused { lock.locked { readFailed = Date() } }
      Self.log.notice(
        "setup read (\(why, privacy: .public)): \(refused ? "a keypad is open" : "no answer", privacy: .public)")
      return nil
    }
    if let i = AnalyzerSetup.read.firstIndex(of: "marker"), i < replies.count {
      onMarkerList?(replies[i], began.time, state.span)
    }
    // Paused, the analyzer draws nothing new: its latest picture as it is.
    let frozen = state.paused == true
    // `panelLater`: the panel read from this picture once the read is kept, in the background.
    var panelFrom: Snapshot?
    if let screen = picture(since: frozen ? .distantPast : since, nth: nth, wait: frozen ? 0 : wait) {
      if panelLater { panelFrom = screen } else { state.panel = settled(readPanel(screen)) }
      state.waterfall = Waterfall.on(screen)
    }
    var readAgain = false
    var estimate = false
    let kept = lock.locked { () -> Bool? in
      // Commands followed while it read: what they left is newer than this read; it's read again before it's relied on.
      guard generation == began.generation else {
        stale = true
        return nil
      }
      // Kept from before where this picture can't tell (a menu over the graph): the waterfall doesn't change by itself.
      if state.waterfall == nil { state.waterfall = current.waterfall }
      // The console can't tell a frozen Trace 1: as the pictures (or the commands sent) told it.
      if state.traceOneFrozen == nil { state.traceOneFrozen = current.traceOneFrozen }
      // SHIFT FREQ, which the console can't tell: the span swept against the one the labels showed.
      let told = Self.shiftRead(
        shown: labelSpan, since: labelSpanSince, swept: state.span, began: began.time,
        known: (current.span, current.frequencyShift, readAt))
      state.frequencyShift = told.shift
      readAgain = told.again
      estimate = Self.mayBeEstimate(state.sweepTime, known: current.sweepTime)
      state.referenceHeld = current.referenceHeld  // the app's own hold, not the analyzer's to tell
      state.attenuationHeld = current.attenuationHeld
      state.referenceManaged = managesReference()
      // With the panel to come, the span waits for it: MULTI BAND's span isn't one to put back.
      if panelFrom == nil, let span = AnalyzerSetup.spanSeen(state) { lastSpan = span }
      followedSincePanelRead = panelFrom == nil ? nil : []
      readAt = began.time
      defer {
        current = state
        stale = readAgain
        readFailed = nil
      }
      return current != state
    }
    guard let changed = kept else {
      Self.log.notice("setup read (\(why, privacy: .public)): commands came while it read; read again")
      return (state, true)
    }
    if changed { onChange?(state) }
    if readAgain { onMayHaveChanged?() }
    if estimate { onReadingsLost?() }
    if let screen = panelFrom {
      Self.log.notice("setup read (\(why, privacy: .public)): the console's part; the panel being read")
      readPanelLater(from: screen, readAt: began.time, for: why)
    } else {
      logFound(state, for: why)
    }
    return (state, false)
  }

  /// Whether a whole read's sweep time may be the analyzer's estimate, so it's read again once a sweep is over: it's
  /// another than was known, by more than the eighth the firmware itself lets pass. Any change, a trace's too, has it
  /// say an estimate for the first sweep after it (sa_core.c `perform`: 0.249 s where the sweep took 0.538 s, a tinySA
  /// Ultra+ ZS406 on v1.4-345). A whole read in that sweep kept it, and the panel, 538 ms before and after, never told
  /// of a change.
  static func mayBeEstimate(_ read: TimeInterval?, known: TimeInterval?) -> Bool {
    guard let read, let known else { return false }
    return abs(read - known) > known / 8
  }

  /// What a read found differing from the recommended set-up, in the log.
  private func logFound(_ state: AnalyzerSetup.State, for why: String) {
    let differences = AnalyzerSetup.differences(
      state, items: Set(AnalyzerSetup.Item.allCases), keeping: keptTrace(), hidingDecay: hidesDecay()
    ).map(\.now)
    let found = differences.isEmpty ? "as recommended" : differences.joined(separator: "; ")
    Self.log.notice("setup read (\(why, privacy: .public)): \(found, privacy: .public)")
  }

  /// The panel as read, SUBTRACT left out when tinySA Screen undid it a moment ago: a "Norm." still there is the panel
  /// not drawn again yet (toggling on it again would turn it back on).
  private func settled(_ panel: AnalyzerSetup.Panel?) -> AnalyzerSetup.Panel? {
    guard var panel, panel.subtract, let toggled = lock.locked({ subtractToggled }),
      Date().timeIntervalSince(toggled) < 10
    else { return panel }
    panel.subtract = false
    return panel
  }

  /// The panel of a read kept without it (`readBetweenSweeps`), read from its picture in the background and added to
  /// what's known when it lands, as the commands followed meanwhile left it, unless a read came after. Set-ups wait for
  /// it (`waitForThePanel`).
  private func readPanelLater(from screen: Snapshot, readAt read: Date, for why: String) {
    panelReading.enter()
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      defer { panelReading.leave() }
      let panel = settled(readPanel(screen))
      let landed = lock.locked { () -> AnalyzerSetup.State? in
        guard readAt == read else { return nil }
        var then = current
        then.panel = panel
        current.panel = AnalyzerSetup.assuming(then, after: followedSincePanelRead ?? []).panel
        followedSincePanelRead = nil
        if let span = AnalyzerSetup.spanSeen(current) { lastSpan = span }
        return current
      }
      guard let landed else {
        Self.log.notice("setup read (\(why, privacy: .public)): the panel left out, a newer read came meanwhile")
        return
      }
      if panel != nil { onChange?(landed) }
      logFound(landed, for: why)
    }
  }

  /// Why a set-up was put off (`Outcome.putOff`), as the window says it.
  public static let screenWaits = "A keypad or another screen covers the tinySA's graph. Close it, then try again."

  /// What `setUp` did: the items put right (as each was before), those it couldn't, and why it couldn't start.
  public struct Outcome: Sendable, Equatable {
    public var fixed: [AnalyzerSetup.Difference] = []
    public var left: [AnalyzerSetup.Difference] = []
    public var failure: String?
    /// MULTI BAND left on because its button isn't pressed on the analyzer's firmware
    /// (`AnalyzerSetup.pressesMultiBand`): what `left` says of it, for a band chosen meanwhile, which has no effect.
    public var multiBandLeftOn: String?
    /// Put off, nothing sent: the analyzer waits on its screen (`waitingScreen`), and `failure` says so.
    public var putOff = false
    /// Max Decay's trace was recommended hidden (`AnalyzerTraces.hidesDecay`), and the trace the markers held their
    /// peaks on (Max Decay then on Trace 3): what `fixed` says of them.
    public var hidingDecay = false
    public var kept: Int?

    public init(fixed: [AnalyzerSetup.Difference] = [], left: [AnalyzerSetup.Difference] = [], failure: String? = nil) {
      self.fixed = fixed
      self.left = left
      self.failure = failure
    }

    /// What was put right, by the items' titles ("Trace 2: Max Decay, Hidden", "Waterfall: Small").
    public var fixedTitles: [String] { fixed.map { $0.item.title(hidingDecay: hidingDecay, keeping: kept) } }
  }

  /// The set-up put as recommended for `items` (Trace 1 always), only what differs: read first unless what's known is
  /// fresh (`fresh` asks for a read all the same), then the console's commands, the waterfall pressed on, and read
  /// again to see what took. `kept`: the trace the analyzer's own markers hold their peaks on, left alone;
  /// `ownMarkers`: those markers are the Peaks menu's choice, so markers on are as they should be. Both are asked once
  /// the set-up is read, so a choice made while it read counts (its commands came meanwhile: read again, they show in
  /// it, and its Trace 3 is left on). `unfreeze`: Trace 1 unfrozen even when it looks live (a frozen trace can't be
  /// read). `mayRead` false: from what's known alone, nothing read and the waterfall not pressed (a program's session
  /// at work, whose sweeps a read would cut). While the analyzer waits on its screen (a keypad, its Version screen),
  /// put off with nothing sent (`Outcome.putOff`), unless `putOffWhileScreenWaits` is false: the person's Reset or Set
  /// Up, whose commands wait for the screen to close as they did (the session holds them, 30 s at most). `hidingDecay`:
  /// Max Decay's trace recommended hidden, or shown; nil for `hidesDecay`'s answer once the set-up is read. `why`: what
  /// asked for it, in the log.
  public func setUp(
    _ items: Set<AnalyzerSetup.Item>, ownMarkers chosen: @autoclosure () -> Bool = false,
    keeping keptNow: @autoclosure () -> Int? = nil, hidingDecay hiddenAsked: Bool? = nil, fresh: Bool = false,
    unfreeze: Bool = false, mayRead: Bool = true, putOffWhileScreenWaits: Bool = true, for why: String = "asked"
  ) -> Outcome {
    working.lock()
    defer { working.unlock() }
    let putsOff = putOffWhileScreenWaits
    // A session opening's panel read under way: the set-up goes by the panel as it was found.
    waitForThePanel()
    // Its commands, the read's too, would get no answer there: none sent, rather than each waited for in vain.
    if putsOff, putOff("setup", for: why) {
      var outcome = Outcome(failure: Self.screenWaits)
      outcome.putOff = true
      return outcome
    }
    let known = state
    // Nothing known yet: read once all the same (a program's first request, the command line alone), but no more: the
    // waterfall's presses, the span and the read after still wait while a program's session is at work.
    // One that didn't answer isn't asked again in a session for a minute: each try cuts a sweep of the program's work.
    let readFirst = mayRead || (known.traces == nil && !readFailedLately)
    let wanted = readFirst && (fresh || isStale || known.traces == nil)
    guard var state = wanted ? read(putOffWhileScreenWaits: putsOff, for: why) : known else {
      return Outcome(failure: "The tinySA didn't answer.")
    }
    state = withSessionSpan(state)
    let ownMarkers = chosen()
    let kept = keptNow()
    let hidden = hiddenAsked ?? hidesDecay()
    // From what's known alone, nothing that redraws all of the screen or sets its span: not the waterfall's presses,
    // the spectrum analyzer's defaults, nor a span in place of zero span.
    let allowed = mayRead ? items : items.subtracting([.waterfall, .analyzer, .span, .multiBand, .points])
    var differences = AnalyzerSetup.differences(
      state, items: allowed, keeping: kept, ownMarkers: ownMarkers, hidingDecay: hidden)
    let before = differences
    // The signal generator first: leaving it sets the analyzer's defaults, so it's read again after.
    if differences.contains(where: { $0.item == .analyzer }) {
      if case .failure(let error) = send(["mode input"]) { return failed(error, left: before) }
      Thread.sleep(forTimeInterval: 1)
      let out = "\(why), out of the signal generator"
      guard let after = read(pictureSince: Date(), wait: 4, putOffWhileScreenWaits: putsOff, for: out) else {
        mayHaveChanged()  // the signal generator left (or not): read again before it's relied on
        return Outcome(left: before, failure: "The tinySA didn't answer.")
      }
      state = after
      differences = AnalyzerSetup.differences(
        state, items: items, keeping: kept, ownMarkers: ownMarkers, hidingDecay: hidden)
    }
    // MULTI BAND's button is pressed by its place in the menu, known for some firmware only: on another it's left on,
    // and the outcome says so.
    let multiBandOn = mayRead && differences.contains { $0.item == .multiBand }
    let firmware = multiBandOn ? firmwareVersion() : nil
    if multiBandOn, !AnalyzerSetup.pressesMultiBand(firmware: firmware) {
      let version = firmware ?? "not known"
      Self.log.notice("setup: MULTI BAND left on, its button's place not known on firmware \(version, privacy: .public)")
    }
    var commands = AnalyzerSetup.commands(
      for: differences, state: state, ownMarkers: ownMarkers, span: lock.locked { lastSpan }, toggles: mayRead,
      firmware: firmware, hidingDecay: hidden, keeping: kept)
    if unfreeze, !commands.contains("trace 1 freeze off") { commands.insert("trace 1 freeze off", at: 0) }
    let sent = Date()
    let asked = items.map(\.rawValue).sorted().joined(separator: " ")
    let sending = commands.joined(separator: "; ") + (differences.contains { $0.item == .waterfall } ? " and the waterfall" : "")
    // The items checked, then what was sent for them: nothing, when what's known is as recommended.
    let said = sending.isEmpty ? "nothing to send" : "sending \(sending)"
    Self.log.notice("setup (\(why, privacy: .public)): \(asked, privacy: .public): \(said, privacy: .public)")
    if !commands.isEmpty {
      if case .failure(let error) = send(commands) { return failed(error, left: before) }
      followed(commands, ours: true)  // what they did, known without reading
      if !mendsLater, mayRead { activeMarker.mend(within: 5) }
    }
    // The waterfall: pressed to small, but not while paused (the button is SINGLE SWEEP then).
    if differences.contains(where: { $0.item == .waterfall }), let waterfall = state.waterfall {
      let paused = differences.contains { $0.item == .sweeping } ? false : state.paused == true
      if !paused { pressWaterfallToSmall(from: waterfall) }
    }
    guard !differences.isEmpty || unfreeze else { return Outcome() }
    // Not read again: what the commands are known to do (one not sent, a SUBTRACT not toggled from what's known, is
    // left as it was).
    guard mayRead else {
      let left = AnalyzerSetup.differences(
        AnalyzerSetup.assuming(state, after: commands), items: allowed, keeping: kept, ownMarkers: ownMarkers,
        hidingDecay: hidden)
      let leftItems = Set(left.map(\.item))
      var outcome = Outcome(fixed: before.filter { !leftItems.contains($0.item) }, left: left)
      outcome.hidingDecay = hidden
      outcome.kept = kept
      return outcome
    }
    // A whole sweep drawn after the commands: the panel (MEASURE, PAUSED) is drawn again only then. Paused or a
    // trigger waiting, and left so, the analyzer draws nothing new: its latest picture as it is.
    let still =
      (state.paused == true || state.panel?.paused == true || state.panel?.armed == true)
      && !commands.contains("trigger auto")
    let again = "\(why), after its commands"
    var after =
      read(
        pictureSince: still ? .distantPast : sent.addingTimeInterval(0.2), nth: still ? 1 : 2, wait: still ? 0 : 8,
        putOffWhileScreenWaits: putsOff, for: again) ?? state
    var left = AnalyzerSetup.differences(
      after, items: items, keeping: kept, ownMarkers: ownMarkers, hidingDecay: hidden)
    // Something not put right yet: the tinySA may not have drawn its panel again. Once more, a moment later.
    if !left.isEmpty, !commands.isEmpty, !still {
      Thread.sleep(forTimeInterval: 1.5)
      after = read(pictureSince: Date(), nth: 1, wait: 4, putOffWhileScreenWaits: putsOff, for: again) ?? after
      left = AnalyzerSetup.differences(
        after, items: items, keeping: kept, ownMarkers: ownMarkers, hidingDecay: hidden)
    }
    let leftItems = Set(left.map(\.item))
    var outcome = Outcome(fixed: before.filter { !leftItems.contains($0.item) }, left: left)
    outcome.hidingDecay = hidden
    outcome.kept = kept
    if multiBandOn, leftItems.contains(.multiBand), !AnalyzerSetup.pressesMultiBand(firmware: firmware) {
      outcome.left = AnalyzerSetup.explaining(left, notPressedOn: firmware)
      outcome.multiBandLeftOn = AnalyzerSetup.multiBandLeftOn(firmware: firmware)
    }
    return outcome
  }

  /// What `decay(hidden:keeping:)` did.
  public enum DecaySwitch: Equatable, Sendable {
    /// Hidden or shown, as asked.
    case switched
    /// Already so: nothing sent.
    case already
    /// Not in Max Decay, so not the recommended one but a trace set on purpose: left as it is.
    case leftAlone(AnalyzerTraces.Trace)
    /// The markers' commands moved Max Decay (`layout`) after it was read: nothing sent, worked out again after them.
    case superseded
    case failed(String)
  }

  /// The commands that move Max Decay between Traces 2 and 3 (the tinySA's markers turned on, moved or off), and the
  /// rule's switch that acts on whichever has it: queued under one lock, so the switch never sends what it worked out
  /// from a layout changed since (the session runs commands in the order they're queued).
  public let layout = LayoutGate()

  /// Max Decay's trace (`AnalyzerTraces.decayTrace`: Trace 2, or Trace 3 while the analyzer's own markers hold their
  /// peaks on Trace 2, `kept`) hidden or shown as the recommended set-up has it for the peaks kept now
  /// (`AnalyzerTraces.hidesDecay`), as the Peaks menu, Peak hold or Peak hold time changes: only a trace in Max Decay,
  /// and only whether it shows (`trace N view off|on`, and `freeze off`), which starts nothing over (firmware v1.4-345,
  /// main.c cmd_trace: they set the trace's flags, not `dirty`). `viewOnly`: `trace N view off|on` alone, a trace the
  /// person froze left frozen (the Max Decay button). The set-up read first unless what's known is fresh. Nothing sent
  /// while the analyzer waits on its screen. `why`: what asked for it, in the log.
  public func decay(hidden: Bool, keeping kept: Int?, viewOnly: Bool = false, for why: String) -> DecaySwitch {
    working.lock()
    defer { working.unlock() }
    let seen = layout.changes
    let n = AnalyzerTraces.decayTrace(keeping: kept)
    let what = "Trace \(n) \(hidden ? "hidden" : "shown")"
    if putOff(what, for: why) { return .failed(Self.screenWaits) }
    let known = isStale ? nil : state.traces
    guard let traces = known ?? read(for: why)?.traces else { return .failed("The tinySA didn't answer.") }
    let trace = traces[n]
    guard trace.mode == .maxDecay else {
      Self.log.notice("\(what, privacy: .public) (\(why, privacy: .public)): left \(trace.description, privacy: .public)")
      return .leftAlone(trace)
    }
    guard trace.on == hidden else { return .already }
    let commands =
      viewOnly
      ? ["trace \(n) view \(hidden ? "off" : "on")"]
      : AnalyzerTraces.setUp(from: traces, only: [n], hidingDecay: hidden, keeping: kept)
    guard let result = send(commands, unchangedSince: seen) else {
      Self.log.notice("\(what, privacy: .public) (\(why, privacy: .public)): the markers moved Max Decay meanwhile")
      return .superseded
    }
    switch result {
    case .failure(let error):
      mayHaveChanged()
      return .failed(error.description)
    case .success(let replies):
      if let refused = zip(commands, replies).lazy.compactMap({ AnalyzerConsole.refusal($1, to: $0) }).first {
        mayHaveChanged()
        if replies.contains(where: { $0.lowercased().contains("keypad active") }) { onPutOff?() }
        return .failed(refused.reason)
      }
    }
    followed(commands, ours: true)
    let said = commands.joined(separator: "; ")
    Self.log.notice("\(what, privacy: .public) (\(why, privacy: .public)): \(said, privacy: .public)")
    return .switched
  }

  /// What `startHoldsOver` did: the traces shown whose holds started over (none held anything: empty, nothing sent),
  /// and when the analyzer took the command; or why nothing was sent.
  public enum HoldsOver: Equatable, Sendable {
    case started(traces: [Int], at: Date)
    case failed(String)
  }

  /// The analyzer's held traces started over, for a recording that starts clean: `calc N` sent again with trace N's
  /// own mode (`AnalyzerTraces.startOver`), which the firmware takes as a clear. Its next sweep starts every trace's
  /// hold over, not only that one's, and no mode changes. The traces read first unless what's known is fresh.
  /// Nothing is sent when no trace shown holds anything, nor while the analyzer waits on its screen (a keypad refuses
  /// it).
  public func startHoldsOver(for why: String) -> HoldsOver {
    working.lock()
    defer { working.unlock() }
    if putOff("holds started over", for: why) { return .failed(Self.screenWaits) }
    var traces = isStale ? nil : state.traces
    if traces == nil {
      guard case .success(let replies) = send(AnalyzerTraces.read), let read = AnalyzerTraces.state(from: replies)
      else { return .failed("The tinySA didn't answer.") }
      traces = read
    }
    guard let traces, let command = AnalyzerTraces.startOver(traces) else {
      Self.log.notice("holds started over (\(why, privacy: .public)): no trace shown holds anything, nothing sent")
      return .started(traces: [], at: Date())
    }
    switch send([command]) {
    case .failure(let error):
      mayHaveChanged()
      return .failed(error.description)
    case .success(let replies):
      if replies.contains(where: { $0.lowercased().contains("keypad active") }) {
        onPutOff?()
        return .failed(Self.screenWaits)
      }
    }
    let took = Date()
    followed([command], ours: true)
    let held = AnalyzerTraces.holding(traces)
    let said = held.map { "\($0)" }.joined(separator: ", ")
    Self.log.notice("holds started over (\(why, privacy: .public)): \(command, privacy: .public), traces \(said, privacy: .public)")
    return .started(traces: held, at: took)
  }

  /// The firmware's version ("v1.4-333"), as the analyzer said it when it was found, or asked now while a feeding
  /// program has it (lent for the question, as for the set-up's commands). Nil when it doesn't say.
  private func firmwareVersion() -> String? {
    if let known = session.analyzer?.firmware, !known.isEmpty { return known }
    guard case .success(let replies) = send(["version"]),
      let line = replies.first?.split(whereSeparator: \.isNewline).first
    else { return nil }
    return Session.shortVersion(String(line))
  }

  /// DISPLAY › WATERFALL pressed until the waterfall is small, the size recommended (each press the next size: off,
  /// small, big, biggest, then off again): four presses at most, each judged from the second picture drawn after it
  /// went. A picture drawn sooner can be from before it, and pressing again on one went a size too far (small to
  /// big).
  private func pressWaterfallToSmall(from start: Waterfall) {
    var seen = start
    for _ in 0..<4 where seen != .small {
      guard case .success = send(Waterfall.press) else { return }
      let went = Date()
      guard let screen = picture(since: went.addingTimeInterval(0.1), nth: 2, wait: 6), let now = Waterfall.on(screen)
      else { return }
      seen = now
    }
    lock.locked { current.waterfall = seen }
  }

  /// A set-up that didn't go through, with the reason ("The tinySA was busy for 30 seconds: try again"): some of its
  /// commands may have gone, so what's known is read again before it's trusted.
  private func failed(_ error: AnalyzerError, left: [AnalyzerSetup.Difference]) -> Outcome {
    mayHaveChanged()
    return Outcome(left: left, failure: error.description)
  }

  /// Commands queued only if no layout change (`layout`) was queued since `seen`, in the same step, and waited for;
  /// nil when one was, nothing queued.
  private func send(_ commands: [String], unchangedSince seen: Int) -> Result<[String], AnalyzerError>? {
    let result = LockedValue<Result<[String], AnalyzerError>?>(nil)
    let finished = DispatchSemaphore(value: 0)
    let session = session
    #if DEBUG
      let standIn = standIn
    #endif
    let queued = layout.unchanged(since: seen) {
      #if DEBUG
        if let standIn {
          result.value = standIn(commands)
          finished.signal()
          return
        }
      #endif
      session.send(commands) { outcome in
        result.value = outcome
        finished.signal()
      }
    }
    guard queued else { return nil }
    guard finished.wait(timeout: .now() + 60) == .success, let outcome = result.value else {
      return .failure(.failed("The tinySA didn't answer in time."))
    }
    return outcome
  }

  /// Commands sent with the live screen paused for a moment, waited for; taken back if they haven't started within
  /// 30 s (they never go later, unasked).
  private func send(_ commands: [String]) -> Result<[String], AnalyzerError> {
    #if DEBUG
      if let standIn { return standIn(commands) }
    #endif
    return session.send(commands, timeout: 30)
  }

  #if DEBUG
    /// Answers the commands in place of the analyzer (the tests): each batch sent, read or set-up.
    var standIn: (([String]) -> Result<[String], AnalyzerError>)?
    /// Reads the screen's panel in place of the Mac's text recognition (the tests: a slow first read).
    var panelStandIn: ((Snapshot) -> AnalyzerSetup.Panel?)?
  #endif

  /// The screen's panel read from a picture (`AnalyzerSetup.panel(on:)`): the Mac's text recognition, whose first read
  /// in a program compiles its models (40 s, minutes on a busy Mac).
  private func readPanel(_ screen: Snapshot) -> AnalyzerSetup.Panel? {
    #if DEBUG
      if let panelStandIn { return panelStandIn(screen) }
    #endif
    return AnalyzerSetup.panel(on: screen)
  }

  /// The `nth` picture drawn at `since` or later: the live screen's, waited for up to `wait` seconds; else one
  /// captured now (the command line alone, no live screen; a paused analyzer), else the latest.
  private func picture(since: Date, nth: Int = 1, wait: TimeInterval) -> Snapshot? {
    // No live screen (the command line alone, or a session's hold with it off): the latest, or one captured now.
    let deadline = Date().addingTimeInterval(session.recorder.latestSnapshot() == nil || !session.live ? 0 : wait)
    var seen: [Date] = []
    while true {
      // Not one the session marked as maybe stale (`Snapshot.levelsMayBeStale`): the panel as it was before a change.
      if let latest = session.recorder.latestSnapshot(), latest.time >= since, !latest.snapshot.levelsMayBeStale {
        if !seen.contains(latest.time) { seen.append(latest.time) }
        if seen.count >= nth { return latest.snapshot }
      }
      if Date() >= deadline { break }
      Thread.sleep(forTimeInterval: 0.05)
    }
    if case .success(let screen)? = session.screenNow(timeout: 10) { return screen }
    return session.recorder.latestSnapshot().flatMap { $0.snapshot.levelsMayBeStale ? nil : $0.snapshot }
  }
}

/// A count of the commands queued that move Max Decay between the tinySA's Traces 2 and 3 (`SetupKeeper.layout`), and
/// the lock they're queued under.
public final class LayoutGate: @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0

  public init() {}

  /// How many have been queued.
  public var changes: Int { lock.locked { count } }

  /// `queue`, which queues commands that move Max Decay, run under the lock, the count raised.
  public func changing(_ queue: () -> Void) {
    lock.locked {
      count += 1
      queue()
    }
  }

  /// `queue` run under the lock if none was queued since `seen`; false, with nothing run, if one was.
  public func unchanged(since seen: Int, _ queue: () -> Void) -> Bool {
    lock.locked {
      guard count == seen else { return false }
      queue()
      return true
    }
  }
}
