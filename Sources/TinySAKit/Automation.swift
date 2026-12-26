import Foundation
import os

/// What other programs can ask of tinySA Screen (the command line, AI agents, scripts): record a GIF for some seconds,
/// capture the seconds the app keeps, save a screenshot, or say what it sees. The same for the open app (asked through
/// its control socket) and for the command line on its own (its own session, without a window).
///
/// A recording or screenshot starts only from a live picture: one that stopped coming (the analyzer unplugged, a feeder
/// gone quiet) is waited for, then refused with the reason, never recorded stale. Whatever happens while it records is
/// in the reply's notes.
///
/// The store edition (`Edition`) keeps what the window asks of it, with no way in for programs: `handle` and `start`,
/// which carry requests out, and programs' sessions are left out, and with them all that only they use.
public final class Automation: @unchecked Sendable {
  public let session: Session
  /// Whether this is the open app (with its window), or the command line alone.
  public let isApp: Bool
  public let version: String
  /// The app's build (its bundle's CFBundleVersion), for `version`; nil built from source.
  public let build: String?
  /// Says something in the window: a recording starting or saved.
  public var announce: ((String) -> Void)?
  /// The analyzer's set-up, read and put as recommended (`AnalyzerSetup`): before a program's screenshots, recordings,
  /// peaks and levels, and from the window (Reset, Trace 1 as the analyzer is found). The window gives its own.
  public var setup: SetupKeeper
  /// What the recommended set-up covers (Settings › Recommended Setup); Trace 1 always.
  public var setupItems: () -> Set<AnalyzerSetup.Item> = { Set(AnalyzerSetup.Item.allCases) }
  /// Whether the Peaks menu's choice is the analyzer's own markers (markers on are as they should be then), and the
  /// trace those markers hold their peaks on (left as it is).
  public var ownMarkersChosen: () -> Bool = { false }
  public var keptTrace: () -> Int? = { nil }
  /// A program's work set the analyzer up first: told what was put right, on the program's thread (the window
  /// places its own markers again after MEASURE went off, and says what changed).
  public var onSetUp: ((SetupKeeper.Outcome) -> Void)?
  /// The names of the programs recording now, for the window's subtitle.
  public var onRecordingsChange: (([String]) -> Void)?
  /// How long to wait for a live picture before giving up.
  public var pictureWait: TimeInterval = 15
  /// Programs' sessions: who uses the analyzer and what for, and who holds it.
  public let sessions = Sessions()
  /// Recordings stopped and open in the window's editor, not saved yet: the app keeps this up to date, for status.
  public var editing: Int {
    get { lock.locked { editorsOpen } }
    set { lock.locked { editorsOpen = newValue } }
  }
  /// How long `peaks` and a recording try again for the screen's labels while they keep changing under the reads. A
  /// read under way is waited for however long it takes (`PeakHold.labelsRead`): the first after a macOS update took
  /// 42 s on an idle M2 and 223 s with every core busy.
  static let labelsWait: TimeInterval = 90

  private let lock = NSLock()
  private var recordingNames: [UUID: String] = [:]
  private var editorsOpen = 0
  /// The request that has set the span for itself, until it's done: one at a time, or they'd put back each other's.
  private var spanHolder: UUID?

  public init(session: Session, isApp: Bool, version: String, build: String? = nil) {
    self.session = session
    self.isApp = isApp
    self.version = version
    self.build = build
    setup = SetupKeeper(session: session)
  }

  /// Sessions whose programs changed the analyzer's settings themselves (`send`): their work isn't set up as
  /// recommended, so their own settings stay (but Trace 1 for peaks and levels).
  private var settingUpThemselves = Set<UUID>()
  /// Sessions that set the analyzer's reference level themselves (`trace reflevel`, `trace scale auto`): the app's
  /// reference level hold leaves it to them until they end.
  private var settingReference = Set<UUID>()
  /// Sessions that set the analyzer's attenuation themselves (`attenuate`): the app's attenuation hold leaves it to
  /// them until they end.
  private var settingAttenuation = Set<UUID>()

  /// Whether a program's session in progress set the attenuation itself.
  public var attenuationTaken: Bool {
    let taking = lock.locked { settingAttenuation }
    return taking.contains { sessions.entry($0) != nil }
  }

  /// Whether a command sets the attenuation: a level, or AUTO.
  public static func setsAttenuation(_ line: String) -> Bool {
    let words = line.split(separator: " ").map { $0.lowercased() }
    return words.count == 2 && words[0] == "attenuate"
  }

  /// Whether a program's session in progress set the reference level itself.
  public var referenceTaken: Bool {
    let taking = lock.locked { settingReference }
    return taking.contains { sessions.entry($0) != nil }
  }

  /// The level the app's reference level hold keeps, and when AUTO goes back on if nothing strong comes meanwhile, for
  /// status; nil when none is held.
  public var referenceHold: (@Sendable () -> (level: Double, autoAt: Date?)?)?
  /// The tinySA's RBW (Hz), sweep time (s) and External gain (dB) as the app's set-up knows them, for status: nothing is
  /// asked of the analyzer for it.
  public var readings: (@Sendable () -> (rbw: Double?, sweepTime: Double?, externalGain: Double?))?

  /// The attenuation the app's attenuation hold keeps, for status; nil when it holds none.
  public var attenuationHold: (@Sendable () -> Double?)?

  /// How close the tinySA's input is to its limits as the window judges it (`InputFlags`): the worst now, and the
  /// signals its side list warns of, each a frequency, how far from it a peak is the same signal (hertz) and its
  /// warning. Nil outside the app.
  public var inputWarnings: (@Sendable () -> (worst: InputWarning?, signals: [(frequency: Int64, near: Int64, warning: InputWarning)]))?

  /// Whether a command sets the reference level: a level (AUTO off), AUTO, or the scale's AUTO (AUTO on).
  public static func setsReference(_ line: String) -> Bool {
    let words = line.split(separator: " ").map { $0.lowercased() }
    return words.first == "trace" && ((words.count == 3 && words[1] == "reflevel") || words == ["trace", "scale", "auto"])
  }

  /// Why no peaks could be held: levels in a unit that isn't decibels (the hold stands aside), else no graph found.
  func noGraphNote() -> String {
    if let unit = levelUnit(), !unit.isDecibels {
      return "Levels are in \(unit.name), and peaks need decibels. Set LEVEL › UNIT to dBm on the tinySA."
    }
    return "No graph to hold peaks on. A menu may be covering it."
  }

  /// Whether a command may put another screen up on the tinySA: a menu's buttons pressed (a form, the file browser, the
  /// Version screen), another mode, a keypad's value set, a preset loaded. The firmware draws such a screen once and
  /// sends no sweep drawing after it, so the live screen brings nothing new: on a tinySA Ultra+ (v1.4-345) the window
  /// kept the graph for 35 s after `menu 11 2` opened the signal generator's form. PAUSE (`menu 1`) isn't one: the
  /// graph stays, and as it resumes the analyzer, a capture taken the paused way would cut the first sweep after it.
  public static func changesScreen(_ line: String) -> Bool {
    if AnalyzerConsole.pressesPause(line) { return false }
    let words = line.split(separator: " ").map { $0.lowercased() }
    switch words.first {
    case "menu", "mode", "text", "load", "recall": return words.count > 1
    default: return false
    }
  }

  /// Before a program's work that shows or reads the analyzer (a screenshot, a recording, its peaks, its levels): the
  /// analyzer set up as recommended where it differs (Settings › Recommended Setup), unless the request says `reset`
  /// false or its session changed the analyzer's settings itself; Trace 1 made live for peaks and levels whatever it
  /// says (`needsTraceOne`). Only over USB from a tinySA Ultra, never while another program holds the analyzer or the
  /// person keeps it. What was put right comes back in the reply's `setUp`.
  private func setUpFirst(_ request: ControlRequest, needsTraceOne: Bool, _ work: () -> ControlReply) -> ControlReply {
    let fixed = setUp(for: request, needsTraceOne: needsTraceOne)
    var reply = work()
    if !fixed.isEmpty { reply.setUp = fixed }
    return reply
  }

  private func setUp(for request: ControlRequest, needsTraceOne: Bool) -> [String] {
    let status = session.status
    guard status.tunable, status.feeder == nil, status.note == nil else { return [] }
    let mine = request.session.flatMap(UUID.init(uuidString:))
    if let holder = sessions.holder, holder.id != mine { return [] }
    // The person keeping the analyzer, or recording it: its settings left as they are meanwhile.
    if sessions.keptByPerson || sessions.personRecordingSince != nil { return [] }
    let ownSettings = mine.map { id in lock.locked { settingUpThemselves.contains(id) } } ?? false
    let items: Set<AnalyzerSetup.Item> =
      request.reset == false || ownSettings ? (needsTraceOne ? AnalyzerSetup.Item.required : []) : setupItems()
    guard !items.isEmpty else { return [] }
    // A program's session at work (this one's, or another's: their sweeps read, timed): set up from what's known,
    // nothing read, the waterfall not pressed; the window reads the setup as the analyzer's own menu closes and follows
    // commands sent.
    let inSession = mine.map { sessions.entry($0) != nil } ?? false
    let othersAtWork = sessions.all.contains { $0.id != mine }
    // The Peaks menu's choice asked once the set-up is read: tinySA Markers chosen meanwhile keeps their held trace.
    // Max Decay's trace hidden or shown as the keeper's settings have it then (`SetupKeeper.hidesDecay`).
    let outcome = setup.setUp(
      items, ownMarkers: self.ownMarkersChosen(), keeping: self.keptTrace(), mayRead: !inSession && !othersAtWork,
      for: "a program's \(request.command)")
    if !outcome.fixed.isEmpty { onSetUp?(outcome) }
    return outcome.fixedTitles
  }

  #if !STORE_EDITION
    /// Carries out a request that came on a connection to the app (`ControlServer`): a session's further lines on it are
    /// its requests, read as they come. A `record` alone on it stops early when its program writes `stop` there (the
    /// command line's first Control-C): its GIF saved, its span put back, as at its end. A `record-start` that starts
    /// clean stops so while it waits for the quiet spell, and nothing is recorded.
    public func handle(_ request: ControlRequest, on connection: ControlConnection) -> ControlReply {
      guard Self.readsStop(request), let lines = connection.lines() else {
        return handle(request, cancelled: { !connection.isOpen() }, send: connection.send, connection: connection)
      }
      defer { lines.close() }
      // `stop`, however its line ends (CR LF too), blank lines before it passed over; any other line is no stop.
      let stop = { () -> Bool in
        while let line = lines.peek() {
          let word = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
          if word == "stop" { return true }
          guard word.isEmpty else { return false }
          _ = lines.next(cancelled: { true })  // a blank line, taken: the one after it looked at
        }
        return false
      }
      return handle(
        request, cancelled: { !connection.isOpen() }, send: connection.send, stopped: stop, connection: connection)
    }
  #endif

  /// Whether a request alone on its connection reads `stop` there: a `record`, and a `record-start` that starts clean.
  static func readsStop(_ request: ControlRequest) -> Bool {
    request.command == "record" || (request.command == "record-start" && request.cleanStart == true)
  }

  /// A recording stopped before it began, as a clean start waited: nothing recorded.
  static let stoppedBeforeItBegan = "Stopped before the recording began. Nothing was recorded."

  #if !STORE_EDITION || STORE_TRIAL
    /// Carries out a request; `cancelled` is asked while it waits (the asking program went away, Control-C).
    public func handle(
      _ request: ControlRequest, cancelled: () -> Bool = { false },
      send line: @escaping (ControlReply) -> Bool = { _ in true }
    ) -> ControlReply {
      handle(request, cancelled: cancelled, send: line, connection: nil)
    }

    /// Carries out a request that may be asked to stop early: a recording stops when `stopped` says so (the command
    /// line's first Control-C), its GIF saved and its span put back. `cancelled` as `handle`'s.
    public func handle(stoppable request: ControlRequest, cancelled: () -> Bool = { false }, stopped: () -> Bool)
      -> ControlReply
    {
      handle(request, cancelled: cancelled, send: { _ in true }, stopped: stopped, connection: nil)
    }
  #endif

  /// The tinySA's level unit as the app knows it (`UnitWatch`): replies with levels say it when it isn't dBm. Nil
  /// (dBm assumed) for the command line alone.
  public var levelUnit: @Sendable () -> LevelUnit? = { nil }

  /// A reply or a followed line with levels, its unit said (`ControlReply.unit`) when it's known and isn't dBm.
  func withUnit(_ reply: ControlReply) -> ControlReply {
    guard reply.peaks != nil || reply.levels != nil, let unit = levelUnit(), unit != .dBm else { return reply }
    var said = reply
    said.unit = unit.name
    return said
  }

  private func handle(
    _ request: ControlRequest, cancelled: () -> Bool, send line: @escaping (ControlReply) -> Bool,
    stopped: () -> Bool = { false }, connection: ControlConnection?
  ) -> ControlReply {
    let line = { [weak self] (reply: ControlReply) -> Bool in line(self?.withUnit(reply) ?? reply) }
    return withUnit(
      carry(request, cancelled: cancelled, send: line, stopped: stopped, connection: connection))
  }

  private func carry(
    _ request: ControlRequest, cancelled: () -> Bool, send line: @escaping (ControlReply) -> Bool,
    stopped: () -> Bool, connection: ControlConnection?
  ) -> ControlReply {
    // A request asked wrongly fails before anything is done, naming the field (`ControlRequest.problem`).
    if let problem = request.validate() { return problem }
    // One of a session that has ended (or is ending): not carried out after it.
    if request.command != "end", let mine = request.session.flatMap(UUID.init(uuidString:)),
      sessions.entry(mine).map({ $0.closing != nil }) ?? !lock.locked({ localSessions.contains(mine) })
    {
      var ended = ControlReply.failure("The session has ended.", code: .cancelled)
      ended.ref = request.ref
      return ended
    }
    // A request that would change the analyzer while another program holds it, or the person keeps it, waits or is
    // refused (`admit`); a recording asked to stop before it began is given up.
    // (A session's hold, being made or taken in one, is let in as it's taken.)
    if !["session", "hold"].contains(request.command),
      var refusal = admit(request, cancelled: { cancelled() || stopped() })
    {
      refusal.ref = request.ref
      return refusal
    }
    // Requests that read pictures over time want the live screen (the command line's own session is quiet for
    // commands): on for them, as it was after. Recordings and followed peaks keep it on as long as they run.
    var reply: ControlReply
    if request.command == "session" {
      reply = newSession(request, cancelled: cancelled, send: line, connection: connection)
    } else if ["record", "capture", "peaks"].contains(request.command), request.follow == nil {
      acquireLive()
      reply = carryOut(request, cancelled: cancelled, send: line, stopped: stopped)
      releaseLive()
    } else {
      reply = carryOut(request, cancelled: cancelled, send: line, stopped: stopped)
    }
    // The window's peak hold paused (its header's Pause, ⌥P): said in the replies that tell of its peaks or show them,
    // as screenshots draw its hold with no new peaks picked up.
    if ["status", "screenshot", "peaks", "trace"].contains(request.command), reply.ok, windowPeaksPaused?() == true {
      reply.peaksPaused = true
    }
    // The request's ref back in its reply, so a program pairs them by it, never by their order (a session's last line
    // carries the ref of the end that asked for it).
    if reply.ref == nil { reply.ref = request.ref }
    return reply
  }

  /// The live screen wanted (pictures over time), by how many: on while any want it, then as it was.
  private var liveUsers = 0
  private var liveBefore = true

  private func acquireLive() {
    lock.locked {
      if liveUsers == 0 {
        liveBefore = session.live
        session.live = true
      }
      liveUsers += 1
    }
  }

  private func releaseLive() {
    lock.locked {
      liveUsers = max(liveUsers - 1, 0)
      if liveUsers == 0 { session.live = liveBefore }
    }
  }

  private func carryOut(
    _ request: ControlRequest, cancelled: () -> Bool, send line: @escaping (ControlReply) -> Bool,
    stopped: () -> Bool = { false }
  ) -> ControlReply {
    switch request.command {
    // Trace 1 live for the peaks, and for a clean start's quiet spell, read from its levels.
    case "record":
      return setUpFirst(request, needsTraceOne: request.peaks != false || request.cleanStart == true) {
        record(request, cancelled: cancelled, stopped: stopped)
      }
    case "record-start":
      return setUpFirst(request, needsTraceOne: request.peaks != false || request.cleanStart == true) {
        recordStart(request, cancelled: cancelled, stopped: stopped)
      }
    case "record-stop": return recordStop(request, cancelled: cancelled)
    case "clear-peaks": return clearPeaks(request)
    case "capture": return capture(request, cancelled: cancelled)
    case "screenshot":
      return setUpFirst(request, needsTraceOne: request.peaks != false) { screenshot(request, cancelled: cancelled) }
    case "sweep": return sweep(request, cancelled: cancelled)
    case "peaks" where request.follow == false: return follow(request, cancelled: cancelled, send: line)
    case "peaks" where request.follow != nil:
      return setUpFirst(request, needsTraceOne: true) { follow(request, cancelled: cancelled, send: line) }
    case "trace" where request.follow == false: return trace(request, cancelled: cancelled, send: line)
    case "trace": return setUpFirst(request, needsTraceOne: true) { trace(request, cancelled: cancelled, send: line) }
    case "peaks": return setUpFirst(request, needsTraceOne: true) { peaks(request, cancelled: cancelled) }
    case "status": return status()
    case "send": return send(request, cancelled: cancelled)
    case "escape": return escape(cancelled: cancelled)
    case "version": return versionReply()
    case "picture": return picture(request)
    case "session": return newSession(request, cancelled: cancelled, send: line, connection: nil)
    case "purpose": return purpose(request)
    case "mark": return mark(request)
    case "hold": return hold(request, cancelled: cancelled)
    case "on-end": return onEnd(request)
    case "end": return endSession(request, cancelled: cancelled)
    case "close":
      guard let close = onClose else {
        var reply = ControlReply(ok: true)
        reply.note = "\(Edition.name)'s window isn't open."
        return reply
      }
      // Asked in a session: closing the window quits the app, which would end the session under its program. The
      // window closes as the session ends instead, as with `closeAtEnd` in its opening request.
      if let mine = request.session.flatMap(UUID.init(uuidString:)), sessions.entry(mine) != nil {
        _ = sessions.update(mine) { $0.closeAtEnd = true }
        var reply = ControlReply(ok: true)
        reply.closed = false
        reply.note = Self.closesAtSessionEnd
        return reply
      }
      // A session that has just ended (its program gone a moment ago) is let go of first.
      let deadline = Date().addingTimeInterval(2)
      while !(sessions.all.isEmpty && recordingsNow.isEmpty), Date() < deadline, !cancelled() {
        Thread.sleep(forTimeInterval: 0.05)
      }
      return close()
    default:
      return .failure(
        "Unknown command \"\(request.command)\". Commands: \(Self.commands.joined(separator: ", ")).", code: .usage)
    }
  }

  /// Whether a session's request can run beside its console work (when asked with a ref): it never uses the
  /// analyzer's console, so the commands after it needn't wait while it makes a GIF, waits for the screen's labels or
  /// watches the peaks for a while. A recording with a span of its own sets it through the console, and a screenshot
  /// captures the screen as the commands before it left it: both in order, with the rest (a screenshot's wait for the
  /// screen's labels beside, `start`).
  public static func runsBeside(_ request: ControlRequest) -> Bool {
    switch request.command {
    case "record-stop", "capture", "status", "version": return true
    // Starting clean sends a command, in order with the session's others.
    case "record": return request.start == nil && request.stop == nil && request.cleanStart != true
    case "peaks": return request.follow == nil
    default: return false
    }
  }

  /// The requests tinySA Screen takes.
  public static let commands = [
    "record", "record-start", "record-stop", "clear-peaks", "capture", "screenshot", "sweep", "peaks", "send", "escape",
    "picture", "session", "hold", "purpose", "on-end", "end", "close", "status", "version", "trace", "mark",
  ]

  /// What this copy can do, by names that stay the same from version to version: a program looks for the one it needs
  /// (`version`). "send-stdin" and the like are the command line's, which carries them out through these requests.
  public static let features = [
    "status", "sweep", "peaks", "screenshot", "screenshot-bare", "record", "capture", "send", "send-stdin", "escape",
    "picture", "version", "error-codes", "command-times", "session", "hold", "purpose", "on-end", "events", "wait",
    "show", "close", "record-start", "record-peaks", "screenshot-peaks", "speed", "caption-purpose",
    "long-recordings", "strip-options", "peaks-follow", "peak-events", "clear-peaks", "peak-hold", "hold-request",
    "session-end", "keep-alive", "request-waiting", "strict-requests", "beside-console", "keep-going",
    "setting-values", "quiet-access", "peak-keys", "person-events", "trace", "data-peaks", "live-whole-reads",
    "session-requests", "session-wrapper", "mark", "live-reads-unechoed", "send-values", "sweeps-dropped",
    "record-stop-line", "first-sweep-read", "data-peaks-exact", "frames-let-go", "no-app-nap", "unread-exact", "setup",
    "peaks-range", "record-kept", "session-close", "clean-start", "peak-heights", "peaks-paused", "peaks-seen",
    "input-warning", "screenshot-label-overflow", "picture-theme",
  ]

  /// The window closing at a program's request (`close`): set by the app, which closes only a window a program
  /// opened, and says no while a recording, the editor or another program would be cut short.
  public var onClose: (() -> ControlReply)?

  /// What `close` answers in a session.
  static let closesAtSessionEnd =
    "\(Edition.name)'s window closes when this session ends, if a program opened it and nothing else is using it."

  /// The names of the programs recording through the app now.
  public var recordingsNow: [String] { lock.locked { recordingNames.values.sorted() } }

  /// Peaks a session follows (`peaks` with follow): its hold, fed every frame, until it asks to stop or ends.
  final class Following: @unchecked Sendable {
    let hold: PeakHold
    var token: UUID?
    let events: Bool
    private let lock = NSLock()
    private var tally = PeakTally()
    private var lastHeld: [PeakTally.Entry]?
    /// How the labels were last said to read while none had been: "reading" or "unreadable".
    private var saidLabels: String?
    /// Stopped: no line of it comes after its last.
    private var stopped = false

    /// The ref of the request that started it: on each of its lines.
    let ref: String?

    init(hold: PeakHold, events: Bool, ref: String?) {
      self.hold = hold
      self.events = events
      self.ref = ref
    }

    /// The lines for the hold as it is from `time` on, handed to `queue` in order, under its lock (so none comes after
    /// its last, `stop`); none once it's stopped.
    func deliver(_ state: PeakHold.State?, at time: Date, to queue: (ControlReply) -> Void) {
      lock.locked {
        guard !stopped else { return }
        for line in heldLines(state, at: time) { queue(line) }
      }
    }

    /// Stopped: no line of it after this, and `last` (peaks.ended) handed to `queue` as its last.
    func stop(last: ControlReply? = nil, to queue: (ControlReply) -> Void = { _ in }) {
      lock.locked {
        stopped = true
        if let last { queue(last) }
      }
    }

    /// The lines for the hold as it is from `time` on (`heldLines`), for one followed alone.
    func lines(_ state: PeakHold.State?, at time: Date) -> [ControlReply] {
      lock.locked { heldLines(state, at: time) }
    }

    /// A peak's each (appeared, rose, left) with events, else the held peaks whenever they change. Until the screen's
    /// labels are first read, the peaks are unknown: peaks.changed says so (its labels "reading", or "unreadable" while
    /// they can't be read, no peaks) as that changes, never that none are held. Under the lock.
    private func heldLines(_ state: PeakHold.State?, at time: Date) -> [ControlReply] {
      let happened = tally.add(state, at: time)
      if events {
        return happened.map { event in
          var line = ControlReply(ok: true)
          line.event = "peak.\(event.kind.rawValue)"
          line.t = Automation.seconds(event.time)
          line.ref = ref
          line.peaks = [Automation.reading(event.peak)]
          return line
        }
      }
      var line = ControlReply(ok: true)
      line.event = "peaks.changed"
      line.t = Automation.seconds(time)
      line.ref = ref
      if lastHeld == nil, let state, state.scale == nil {
        let labels = hold.readingLabels ? "reading" : "unreadable"
        guard labels != saidLabels else { return [] }
        saidLabels = labels
        line.labels = labels
        return [line]
      }
      let held = tally.held
      guard held != lastHeld else { return [] }
      lastHeld = held
      line.peaks = held.map { Automation.reading($0) }
      if state?.scale != nil { line.labels = "read" }
      return [line]
    }
  }
  private var following: [UUID: Following] = [:]

  /// A peak as a reply gives it: its level to a tenth of a dB, its times in seconds since 1970.
  /// A peak as replies give it: its level to a tenth of a dB as the screen resolves it, or to a hundredth from the
  /// levels themselves (`exact`).
  static func reading(_ peak: PeakTally.Entry, exact: Bool = false) -> PeakReading {
    let places = exact ? 100.0 : 10.0
    var reading = PeakReading(
      frequency: peak.frequency, level: (peak.level * places).rounded() / places, number: peak.number, at: seconds(peak.at),
      first: seconds(peak.first), last: seconds(peak.last), held: peak.held, segment: peak.segment, why: peak.why?.rawValue)
    reading.key = peak.key
    reading.since = peak.since == .distantPast ? nil : seconds(peak.since)
    reading.byHand = peak.byHand ? true : nil
    return reading
  }

  /// The peaks followed: in a session, its events from now on (until its seconds are over, then peaks.ended; until it
  /// asks to stop, follow false, or ends); alone, the lines on this connection until its seconds are over (none: until
  /// it goes away). A hold as the window's (Settings' period and count, or the count asked for), from now.
  private func follow(_ request: ControlRequest, cancelled: () -> Bool, send: (ControlReply) -> Bool) -> ControlReply {
    let mine = request.session.flatMap(UUID.init(uuidString:)).flatMap { sessions.entry($0) == nil ? nil : $0 }
    if request.follow == false {
      guard let mine else { return .failure("follow false stops a session's followed peaks. Send it in a session.", code: .usage) }
      stopFollowing(mine)
      return ControlReply(ok: true)
    }
    if let seconds = request.seconds, seconds < 1 { return .failure("Follow for at least 1 second.", code: .usage) }
    if let failure = waitForPicture(cancelled: cancelled) { return failure }
    guard session.status.instrument != .nanoVNA else { return .failure("Peaks work only with a tinySA.", code: .unsupported) }
    // The labels' scale learned first, as `peaks` does (with the window closed, the analyzer asked its span and scale
    // once), unless a program reads every sweep's levels now: asking would take sweeps from its reads.
    if !session.levelsReadEverySweep { learnScale() }
    let settings = peakSettings(for: request)
    let hold = PeakHold()
    hold.unit = levelUnit()  // its levels' text in the tinySA's unit, and aside in one that isn't decibels
    hold.window = request.peakHold.map { $0 > 0 ? $0 : nil } ?? settings.window  // the window's period, so peaks leave
    hold.peakCount = request.count.map { min(max($0, 1), PeakHold.mostPeaks) } ?? settings.count
    hold.rule = settings.rule
    let followed = Following(hold: hold, events: request.events == true, ref: request.ref)
    if let mine {
      stopFollowing(mine)
      hold.onChange = { [weak self] state, time in
        followed.deliver(state, at: time ?? Date()) { self?.sessions.queue($0, for: mine) }
      }
      acquireLive()  // until it stops following
      followed.token = feed(hold, from: Date())
      lock.locked { following[mine] = followed }
      // With seconds: over then, and said (peaks.ended, with its ref), unless it was stopped or followed afresh first.
      if let seconds = request.seconds {
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [weak self] in
          var ended = ControlReply(ok: true)
          ended.event = "peaks.ended"
          ended.ref = request.ref
          self?.stopFollowing(mine, only: followed, saying: ended)
        }
      }
      return ControlReply(ok: true)  // its lines come as the session's events
    }
    // Alone: the lines sent from here, in order, as they come.
    acquireLive()
    defer { releaseLive() }
    let queue = LineQueue()
    hold.onChange = { state, time in queue.add(followed.lines(state, at: time ?? Date())) }
    let token = feed(hold, from: Date())
    defer { session.removeFrameHandler(token) }
    // The reply first (it follows now), then its lines as events, numbered as a session's are, then peaks.ended.
    var first = ControlReply(ok: true)
    first.ref = request.ref
    guard send(first) else { return .failure("Cancelled", code: .cancelled) }
    var numbers = EventNumbers()
    let end = request.seconds.map { Date().addingTimeInterval($0) }
    while !cancelled(), end.map({ Date() < $0 }) ?? true {
      for line in queue.take() where !send(numbers.next(line)) { return .failure("Cancelled", code: .cancelled) }
      Thread.sleep(forTimeInterval: 0.1)
    }
    for line in queue.take() { _ = send(numbers.next(line)) }
    var last = ControlReply(ok: true)
    last.event = "peaks.ended"
    last.ref = request.ref
    return numbers.next(last)
  }

  /// Feeds a hold the screen as it is now, then every frame after it, in order and none missed: the frames asked for
  /// first, then the latest picture unless a newer frame came meanwhile (each dated `from` at the earliest: the screen
  /// as it was when asked counts from then). The frames' token, to stop.
  private func feed(_ hold: PeakHold, from start: Date? = nil) -> UUID {
    let order = FrameOrder()
    let token = session.onFrame { snapshot, time in
      order.next(time) { hold.add(snapshot, at: max(time, start ?? time)) }
    }
    if let (snapshot, time) = session.recorder.latestSnapshot() {
      order.next(time) { hold.add(snapshot, at: max(time, start ?? time)) }
    }
    return token
  }

  /// Sweeps streamed (`trace`): each sweep's levels as a sweep event, read the moment it's drawn (over the live
  /// screen while the analyzer sweeps: the window and its GIFs keep every sweep), or by `waitscan 1` then `data`
  /// while it's paused; with peaks, the held peaks of the levels themselves on each ("from": "data"). In a session, as
  /// its events until it asks to stop (follow false), the sweeps or seconds are over, or it ends; alone, the lines on
  /// this connection. sweeps.ended says how many, and how many went by unread ("missed": never dropped silently).
  private func trace(_ request: ControlRequest, cancelled: () -> Bool, send: (ControlReply) -> Bool) -> ControlReply {
    let mine = request.session.flatMap(UUID.init(uuidString:)).flatMap { sessions.entry($0) == nil ? nil : $0 }
    if request.follow == false {
      guard let mine else { return .failure("follow false stops a session's sweeps. Send it in a session.", code: .usage) }
      lock.locked { tracing[mine]?.stopped = true }
      return ControlReply(ok: true)
    }
    if let failure = waitForPicture(cancelled: cancelled) { return failure }
    guard session.status.instrument == .tinySA else {
      return .failure("Sweeps can be read only from a tinySA.", code: .unsupported)
    }
    let stream = Tracing(request: request, settings: peakSettings(for: request), session: session)
    if let mine {
      lock.locked {
        tracing[mine]?.stopped = true
        tracing[mine] = stream
      }
      Thread { [weak self] in
        guard let self else { return }
        let ended = { self.sessions.entry(mine).map { $0.closing != nil } ?? true }
        var last = self.runTrace(stream, cancelled: { stream.stopped || ended() }) {
          self.sessions.queue($0, for: mine)
          return true
        }
        if last.event == nil {
          // Failed before its first sweep (a keypad open, say): its end all the same, with why, for the request it
          // answers (its ref).
          var end = ControlReply(ok: true)
          end.event = "sweeps.ended"
          end.ref = request.ref
          end.n = 0
          end.missed = 0
          end.note = last.error
          end.code = last.code
          last = end
        }
        self.sessions.queue(last, for: mine)
        self.lock.locked { if self.tracing[mine] === stream { self.tracing[mine] = nil } }
      }.start()
      return ControlReply(ok: true)  // its sweeps come as the session's events
    }
    var first = ControlReply(ok: true)
    first.ref = request.ref
    guard send(first) else { return .failure("Cancelled", code: .cancelled) }
    var numbers = EventNumbers()
    var last = runTrace(stream, cancelled: cancelled) { send(numbers.next($0)) }
    last = numbers.next(last)
    return last
  }

  /// A stream's held peaks, as its sweep events give them.
  private static func peakReadings(_ hold: LevelHold, _ stream: Tracing) -> [PeakReading] {
    hold.peaks(count: stream.count, rule: stream.rule).enumerated().map { rank, peak in
      // From the levels themselves: to a hundredth of a dB, as the analyzer gives them.
      var reading = PeakReading(frequency: peak.frequency ?? 0, level: (peak.level * 100).rounded() / 100)
      reading.number = rank + 1
      reading.at = Self.seconds(peak.at)
      return reading
    }
  }

  /// A sweep stream's state: what it asked for, its count, its peaks held from the levels.
  private final class Tracing: @unchecked Sendable {
    let request: ControlRequest
    var stopped = false
    var hold: LevelHold?
    let count: Int
    let rule: PeakRule
    let bottom: ScreenBottom

    init(request: ControlRequest, settings: PeakSettings, session: Session) {
      bottom = ScreenBottom(session)
      self.request = request
      count = request.count.map { min(max($0, 1), PeakHold.mostPeaks) } ?? settings.count
      rule = settings.rule
      if request.peaks == true {
        hold = LevelHold(window: request.peakHold.map { $0 > 0 ? $0 : nil } ?? settings.window)
      }
    }
  }

  private var tracing: [UUID: Tracing] = [:]

  /// The sweeps read and sent as events until the stream's end (its sweeps, its seconds) or `cancelled`: the
  /// sweeps.ended line to finish with.
  private func runTrace(_ stream: Tracing, cancelled: () -> Bool, send: (ControlReply) -> Bool) -> ControlReply {
    let request = stream.request
    let array = request.trace ?? 2
    let end = request.seconds.map { Date().addingTimeInterval($0) }
    var n = 0
    var missed = 0
    var fromScreen = 0
    var lastSweep: Int?
    var span = session.spanRead?.span
    var problem: ControlReply?
    var scales = ScreenScales()
    while !cancelled(), request.sweeps.map({ n < $0 }) ?? true, end.map({ Date() < $0 }) ?? true {
      if span == nil, case .success(let run) = session.console(["sweep"]), let reply = run.sent.first?.reply {
        span = SweepRange(reply: reply)
      }
      switch session.console(["waitscan 1", "data \(array)"]) {
      case .failure(let error):
        problem = .failure(error.description, code: Self.code(error))
      case .success(let run):
        guard run.stopped == nil, run.sent.count == 2, let levels = LevelHold.levels(run.sent[1].reply) else {
          problem = .failure(
            run.stopped?.reason ?? "Couldn't read the tinySA's sweep.", code: run.stopped?.code ?? .failed)
          break
        }
        let read = run.sent[1]
        if let known = session.spanRead?.span { span = known }  // a span the program set meanwhile, read back
        // Sweeps between this read and the one before went by unread: the read held back while the Mac was behind
        // the drawing, as it would cut the next sweep, and the analyzer keeps only its latest sweep's levels. Each one's
        // levels from its own picture instead (the live trace, Trace 1's), marked as the screen's, so none is lost;
        // missed only when its picture is gone too.
        if let sweep = read.sweep {
          if let lastSweep, sweep > lastSweep + 1 {
            for unread in (lastSweep + 1)..<sweep {
              guard array == 2, request.sweeps.map({ n < $0 - 1 }) ?? true,
                let picture = session.picture(ofSweep: unread),
                let screenLevels = scales.levels(on: picture.snapshot, points: levels.count)
              else {
                missed += 1
                continue
              }
              n += 1
              fromScreen += 1
              var line = ControlReply(ok: true)
              line.event = "sweep"
              line.ref = request.ref
              line.n = n
              line.source = "screen"
              let ended = picture.time  // its drawing's end, as reads time theirs
              line.t0 = session.picture(ofSweep: unread - 1).map { Self.seconds($0.time) }  // as the one before ended
              line.t1 = Self.seconds(ended)
              line.sweep = span.map { SweepRange(start: $0.start, stop: $0.stop, points: screenLevels.count) }
              line.levels = screenLevels
              line.missed = missed
              line.unread = fromScreen
              if var hold = stream.hold {
                hold.span = line.sweep
                hold.add(screenLevels, at: ended)
                stream.hold = hold
                line.peaks = Self.peakReadings(hold, stream)
                line.from = "screen"
              }
              if !send(line) { return .failure("Cancelled", code: .cancelled) }
            }
          }
          lastSweep = sweep
        }
        n += 1
        var line = ControlReply(ok: true)
        line.event = "sweep"
        line.ref = request.ref
        line.n = n
        // The sweep's start and the moment it was done: over the live screen the read's (the sweep it read),
        // paused the wait's (the sweep it ran).
        let timing = read.sweep != nil ? read : run.sent[0]
        line.t0 = Self.seconds(timing.t0)
        line.t1 = Self.seconds(timing.t1)
        line.sweep = span.map { SweepRange(start: $0.start, stop: $0.stop, points: levels.count) }
        line.levels = levels
        line.missed = missed
        if fromScreen > 0 { line.unread = fromScreen }
        if var hold = stream.hold {
          hold.span = line.sweep
          hold.bottomLevel = stream.bottom.current()
          hold.add(levels, at: timing.t1)
          stream.hold = hold
          line.peaks = Self.peakReadings(hold, stream)
          line.from = "data"
        }
        if !send(line) { return .failure("Cancelled", code: .cancelled) }
      }
      if problem != nil { break }
    }
    if let problem, n == 0 { return problem }
    var last = ControlReply(ok: true)
    last.event = "sweeps.ended"
    last.ref = request.ref
    last.n = n
    last.missed = missed
    if fromScreen > 0 { last.unread = fromScreen }  // of the n, those from the screen
    if let problem {
      last.note = problem.error
      last.code = problem.code
    }
    return last
  }

  /// A session's peaks no longer followed (`only`: if they're still the ones it began), `last` (peaks.ended) its
  /// last line; whether they were.
  @discardableResult
  private func stopFollowing(_ id: UUID, only: Following? = nil, saying last: ControlReply? = nil) -> Bool {
    let stopped = lock.locked { () -> Following? in
      guard let followed = following[id], only.map({ $0 === followed }) ?? true else { return nil }
      return following.removeValue(forKey: id)
    }
    guard let followed = stopped else { return false }
    followed.stop(last: last) { self.sessions.queue($0, for: id) }  // a frame's lines mid-way go first, none after
    if let token = followed.token { session.removeFrameHandler(token) }
    followed.hold.onChange = nil
    releaseLive()
    return true
  }

  #if !STORE_EDITION
    /// A session's events queued since it last looked, for the command line's own sessions (the app sends them).
    public func events(for id: String) -> [ControlReply] {
      guard let mine = UUID(uuidString: id) else { return [] }
      syncHold()
      noteBorrower(for: mine)
      return sessions.takeEvents(mine)
    }
  #endif

  /// How programs' GIFs and screenshots hold the peaks: the window's period, count and rule for labels (Settings › Peak
  /// hold), drawn as labels in the window's colours. The app and the command line set it from Settings.
  public struct PeakSettings: Sendable {
    public var window: TimeInterval?
    public var count: Int
    public var look: PeakLook
    /// Which tops get labels (Settings' minimum and relative height): every way peaks are found takes it, a request's
    /// own values over it (`ControlRequest.rule(over:)`).
    public var rule: PeakRule
    /// A GIF's or a program's picture's labels above the screen (Settings › GIFs › Allow label overflow, `GIFOptions.labelsAbove`), a
    /// request's own `labelsAbove` over it.
    public var labelsAbove: Bool
    /// The theme the app's own GIFs have now, for a program that asks for the window's (`ControlRequest.ThemeChoice`).
    public var theme: PictureTheme
    /// The look's colours in a light GIF or picture, where they differ.
    public var lightLook: PeakLook?

    public init(
      window: TimeInterval?, count: Int, look: PeakLook, rule: PeakRule = .standard, labelsAbove: Bool = true,
      theme: PictureTheme = .dark, lightLook: PeakLook? = nil
    ) {
      self.theme = theme
      self.lightLook = lightLook
      self.window = window
      self.count = count
      self.look = look
      self.rule = rule
      self.labelsAbove = labelsAbove
    }
  }
  public var peakSettings: () -> PeakSettings = { PeakSettings(window: 60, count: 5, look: PeakLook(readouts: .labels)) }

  /// Settings' peak settings with a request's own rule for labels.
  func peakSettings(for request: ControlRequest) -> PeakSettings {
    var settings = peakSettings()
    settings.rule = request.rule(over: settings.rule)
    return settings
  }
  /// The window's own peak hold, while it's on: a screenshot's peaks when no recording of a program holds any.
  public var windowPeaks: (() -> PeakHold.State?)?
  /// Whether the window's peak hold is paused (`PeakHold.paused`).
  public var windowPeaksPaused: (() -> Bool)?

  /// A recording a program started (`record-start`), until it stops it (`record-stop`), its session ends, or the app
  /// quits (saved then too); or a `record` for its seconds. Its frames are kept as long as it runs; with peaks, a hold
  /// of its own from its start, with the window's rules.
  private final class ProgramRecording: @unchecked Sendable {
    let id: String
    let frames: UUID
    let output: URL
    let request: ControlRequest
    let session: UUID?
    let name: String
    /// When it began: its frames' start, the first moment of its GIF.
    let began: Date
    let settings: PeakSettings
    var hold: PeakHold?
    var token: UUID?
    private let lock = NSLock()
    /// Its hold's changes: their states older than `secondsInMemory`, in a file (`MomentList`).
    private var moments: MomentList
    private var purposes: [ClipNote] = []
    private var noted: [Mark] = []

    init(
      id: String, frames: UUID, began: Date, output: URL, request: ControlRequest, session: UUID?, name: String,
      settings: PeakSettings, secondsInMemory: TimeInterval = FrameRecorder.longestAllowed
    ) {
      moments = MomentList(seconds: secondsInMemory)
      self.id = id
      self.began = began
      self.frames = frames
      self.output = output
      self.request = request
      self.session = session
      self.name = name
      self.settings = settings
    }

    /// The hold's state from `time` on: only when it changed (a recording of hours notes its changes, not its sweeps).
    func noteHold(_ state: PeakHold.State?, at time: Date) {
      lock.locked {
        if let last = moments.last, last.state == state { return }
        moments.append(PeakMoment(time: max(time, moments.last?.time ?? time), state: state))
      }
    }

    func notePurpose(_ text: String?, at time: Date) { lock.locked { purposes.append(ClipNote(time: time, text: text)) } }
    func mark(_ text: String, at time: Date) { lock.locked { noted.append(Mark(t: Automation.seconds(time), text: text)) } }
    var marks: [Mark] { lock.locked { noted } }

    /// The levels programs read meanwhile (`data 2`) of the sweeps it shows, for its peaks from them when it holds
    /// every one's (`"from": "data"`), heard from before its frames began; and the session's sweeps when it began, to
    /// tell. Set before it's running, as its handler and the sweep ends kept for it.
    var kept: RecordingLevels?
    var levelsToken: UUID?
    /// The session keeps the end of each sweep from its first on while it runs (`keepSweepEnds`).
    var sweepEndsKept: UUID?
    var sweepsAtStart = 0

    /// The first sweep: the one being drawn as it began, or one over already.
    var firstSweep: Int? { kept?.first }

    func clearLevels(at time: Date, firstEnded: Date?) { kept?.clear(at: time, firstEnded: firstEnded) }

    /// Stopped: levels coming now are held only if it shows their sweep, as `finishLevels` says.
    func stopLevels() { kept?.stop() }

    /// The sweeps it shows (in order) whose levels it doesn't hold; nil without levels kept.
    func finishLevels(shown: [Int]) -> [Int]? { kept?.finish(shown: shown) }

    var levels: LevelPeaks? { kept?.peaks }

    var held: [PeakMoment] { lock.locked { moments.all } }
    var notes: [ClipNote] { lock.locked { purposes } }

    /// Its id within its session's (or among those of no session): another program's recording of the same id is
    /// another recording, which this one's program can't stop or clear.
    var key: String { Self.key(session, id) }
    static func key(_ session: UUID?, _ id: String) -> String { "\(session?.uuidString ?? "-")/\(id)" }
  }
  /// A recording's levels from the reads (`ShownLevels`), heard on the session's thread from before its frames begin,
  /// so that no read's levels come between its start and its handler.
  private final class RecordingLevels: @unchecked Sendable {
    /// The sweep counted before it began: the one being drawn then, or one over already.
    let first: Int
    private let lock = NSLock()
    private var shown: ShownLevels

    init(first: Int, window: TimeInterval?, count: Int, rule: PeakRule) {
      self.first = first
      shown = ShownLevels(first: first, window: window, count: count, rule: rule)
    }

    /// The recording began at `time`, its handler taken a moment before (so that no read's levels come between).
    func begin(at time: Date, firstEnded: Date?) { lock.locked { shown.begin(at: time, firstEnded: firstEnded) } }

    /// A sweep's levels, read (`done`: when it was done; `firstEnded`: when the first sweep's drawing ended, if known).
    func heard(_ levels: [Double], done: Date, span: SweepRange?, sweep: Int, firstEnded: Date?) {
      lock.locked { shown.heard(levels, done: done, span: span, sweep: sweep, firstEnded: firstEnded) }
    }

    func clear(at time: Date, firstEnded: Date?) { lock.locked { shown.clear(at: time, firstEnded: firstEnded) } }
    func stop() { lock.locked { shown.stop() } }
    func finish(shown list: [Int]) -> [Int] { lock.locked { shown.finish(shown: list) } }
    var peaks: LevelPeaks { lock.locked { shown.peaks } }
  }

  /// Programs' recordings running, by their session's key and id (`ProgramRecording.key`).
  private var programRecordings: [String: ProgramRecording] = [:]

  /// A `record` under way. Its session's end and the app's quitting wait for it, so its GIF is whole before the
  /// session says what it saved, or the app goes. Its file and `stopAsked` are read and set under the lock.
  private final class RecordUnderWay: @unchecked Sendable {
    let session: UUID?
    let over = DispatchGroup()
    /// The GIF it saved, once it has.
    var file: String?
    /// The app is quitting: stopped and saved now.
    var stopAsked = false

    init(session: UUID?) {
      self.session = session
      over.enter()
    }
  }

  private var recordsUnderWay: [ObjectIdentifier: RecordUnderWay] = [:]

  /// The `record`s under way that `mine` picks, waited for until each has saved its GIF, however long that takes, or
  /// until `stop` (the app quitting without waiting any more): the GIFs they saved.
  private func recordsSaved(where mine: (RecordUnderWay) -> Bool, until stop: () -> Bool = { false }) -> [String] {
    let waited = lock.locked { recordsUnderWay.values.filter(mine) }
    var files: [String] = []
    for record in waited {
      while record.over.wait(timeout: .now() + 0.1) == .timedOut {
        if stop() { return files }
      }
      if let file = lock.locked({ record.file }) { files.append(file) }
    }
    return files
  }
  /// Sessions closed (or closing): a recording of one that began just as it closed isn't left running.
  private var closedSessions = Set<UUID>()
  /// As long as a recording may run: for ever, near enough.
  private static let unlimited: TimeInterval = 10 * 365 * 24 * 3600

  // MARK: Sessions

  /// Whether a request would change the analyzer (or drive it): what a hold keeps from other programs.
  static func changesAnalyzer(_ request: ControlRequest) -> Bool {
    switch request.command {
    case "send", "escape", "picture": return true
    case "sweep": return request.start != nil || request.stop != nil
    // Starting clean clears the analyzer's held traces.
    case "record": return request.start != nil || request.stop != nil || request.cleanStart == true
    case "record-start": return request.cleanStart == true
    default: return false
    }
  }

  /// A request that would change the analyzer: let through, or refused, or waited with. Another program's hold makes
  /// it fail at once with busy (or wait as long as asked); the person keeping the analyzer, or recording in the window,
  /// makes it wait (until they let go, or as long as asked, then held), in line with the others waiting, the window
  /// naming them. A recording doesn't hold back a session made before it began: it records what that program does. A
  /// session the window ended gets held for good.
  /// With `taking`, a session that holds the analyzer: taken in the same step as the check that it's free (two let in
  /// at once never both hold it), the one that lost waiting on in line (or busy, without a wait).
  private func admit(_ request: ControlRequest, cancelled: () -> Bool, taking: Sessions.Entry? = nil) -> ControlReply? {
    admission(request, cancelled: cancelled, taking: taking).refusal
  }

  /// `admit`'s answer, whether it had to wait for it (held back, or in line behind others), and what held it back last
  /// (nil when nothing did).
  private func admission(_ request: ControlRequest, cancelled: () -> Bool, taking: Sessions.Entry? = nil)
    -> (refusal: ControlReply?, waited: Bool, heldBy: Sessions.WaitingFor?)
  {
    guard Self.changesAnalyzer(request) || (["session", "hold"].contains(request.command) && request.hold == true)
    else { return (nil, false, nil) }
    let mine = request.session.flatMap(UUID.init(uuidString:)) ?? taking?.id
    let entry = request.session.flatMap(UUID.init(uuidString:)).flatMap(sessions.entry) ?? taking
    if entry?.ended == true {
      return (
        .failure("The person using \(Edition.name) took the tinySA back. This session's hold has ended.", code: .held),
        false, nil
      )
    }
    let deadline = request.wait.map { Date().addingTimeInterval(max(0, $0)) }
    var place: UUID?
    var told: Sessions.WaitingFor?
    var waited = false
    var heldBy: Sessions.WaitingFor?
    defer { if let place { sessions.stopWaiting(place) } }
    while true {
      let holder = sessions.holder.flatMap { $0.id == mine ? nil : $0 }
      let kept = sessions.keptByPerson
      let recording = sessions.personRecordingSince.map { since in entry.map { $0.opened >= since } ?? true } ?? false
      // In turn: a request just come (no place in line yet) goes after those already waiting that could go now too.
      let first = sessions.isFirst(place)
      if holder == nil, !kept, !recording, first {
        guard let taking else { return (nil, waited, heldBy) }
        if sessions.addIfFree(taking) == nil {
          syncHold()
          return (nil, waited, heldBy)  // it holds the analyzer now
        }
        continue  // another took it a moment before: in line for it
      }
      if let holder, deadline == nil || Date() > deadline! {
        var reply = ControlReply.failure(
          "\(holder.name)\(holder.pid.map { " (process \($0))" } ?? "") is holding the tinySA"
            + (holder.purpose.map { " for \($0)" } ?? "") + ".", code: .busy)
        reply.holder = holder.holder
        return (reply, waited, heldBy)
      }
      if holder == nil, kept || recording, let deadline, Date() > deadline {
        let refusal = ControlReply.failure(
          kept
            ? "The person using \(Edition.name) is keeping the tinySA to themselves."
            : "The person using \(Edition.name) is recording. Changes to the tinySA wait until the recording ends.",
          code: .held)
        return (refusal, waited, heldBy)
      }
      // In line, for the holder, the person or their recording, or (nothing holding it back) behind the requests that
      // came first, for what they wait for: the window names who waits, and they go on in turn.
      let held = holder != nil || kept || recording
      let why: Sessions.WaitingFor =
        holder.map { .holder($0.name) }
        ?? (kept ? .person : recording ? .recording : sessions.waiting.first?.why ?? .person)
      if held { heldBy = why }
      if let place {
        if held { sessions.waits(place, for: why) }
      } else {
        place = sessions.startWaiting(
          entry?.name ?? request.name ?? "A program", for: why, session: entry?.id, opened: entry?.opened)
      }
      // A session's program told what its request waits for, once (again only when that changes); a session being
      // made has no events yet. A moment in line behind others isn't said.
      if held, why != told, let mine, sessions.entry(mine) != nil {
        told = why
        sessions.queue(Self.waiting(request, for: why, holder: holder), for: mine)
      }
      if cancelled() { return (.failure("Cancelled", code: .cancelled), waited, heldBy) }
      waited = true
      Thread.sleep(forTimeInterval: 0.2)
    }
  }

  /// A session takes the hold (`hold` true: waiting, as any change would, as long as asked) or lets go of it (false),
  /// staying on either way. Taking it is said by the reply and a hold.granted event; a session whose hold the window
  /// ended can't take it again.
  private func hold(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    guard let mine = request.session.flatMap(UUID.init(uuidString:)), var entry = sessions.entry(mine) else {
      return .failure("hold takes or releases the analyzer for a session. Send it in one.", code: .usage)
    }
    guard let wanted = request.hold else {
      return .failure("hold: true to take the analyzer, false to release it", code: .usage)
    }
    var reply = ControlReply(ok: true)
    if !wanted {
      if entry.holds {
        sessions.letGo(mine)
        syncHold()
      }
      reply.holding = false
      reply.holder = sessions.holder?.holder
      return reply
    }
    if !(entry.holds && !entry.ended) {
      entry.holds = true
      if let refusal = admit(request, cancelled: cancelled, taking: entry) { return refusal }
      var granted = ControlReply(ok: true)
      granted.event = "hold.granted"
      granted.ref = request.ref
      granted.note = "This session holds the tinySA. No other program can change it until the hold ends."
      sessions.queue(granted, for: mine)
    }
    reply.holding = true
    reply.holder = entry.holder
    return reply
  }

  /// The event saying what a session's request waits for: the person keeping the analyzer, their recording, or
  /// another program's hold.
  static func waiting(_ request: ControlRequest, for why: Sessions.WaitingFor, holder: Sessions.Entry?) -> ControlReply {
    var event = ControlReply(ok: true)
    event.event = "request.waiting"
    event.ref = request.ref
    switch why {
    case .person:
      event.`for` = "person"
      event.note = "Waiting while the person using \(Edition.name) is keeping the tinySA to themselves."
    case .recording:
      event.`for` = "recording"
      event.note = "Waiting until the person using \(Edition.name) stops recording."
    case .holder(let name):
      event.`for` = "holder"
      event.holder = holder?.holder
      event.note = "Waiting while \(name) holds the tinySA."
    }
    return event
  }

  #if !STORE_EDITION
    /// A session: the program named in the window (and what for) as long as its connection stays open, holding the
    /// analyzer with hold. Its first line says it's made; then its events (`Sessions`), the analyzer going off USB and
    /// coming back, and the replies to the requests it writes on its connection (`listen`); when the program goes, its
    /// end commands are sent.
    private func newSession(
      _ request: ControlRequest, cancelled: () -> Bool, send: @escaping (ControlReply) -> Bool,
      connection: ControlConnection?
    ) -> ControlReply {
      let id = UUID()
      let entry = Sessions.Entry(
        id: id, name: request.name ?? "a program", pid: request.pid, purpose: request.purpose, holds: request.hold == true)
      if entry.holds {
        if let refusal = admit(request, cancelled: cancelled, taking: entry) { return refusal }
      } else {
        sessions.add(entry)
      }
      learnSetUpBeforeASession()
      let first = hello(session: id.uuidString)
      var watch = PictureWatch()
      var numbers = EventNumbers()
      if send(first) {
        if let connection { listen(to: connection, in: id, asked: request, send: send) }
        events: while !cancelled(), sessions.entry(id)?.closing == nil {
          syncHold()  // the window may have ended the hold
          noteBorrower(for: id)
          for event in sessions.takeEvents(id) where !send(numbers.next(event)) { break events }
          if let event = watch.event(session.status, newest: session.pictureCame, span: { self.spanOnScreenNow(stop: { cancelled() || self.sessions.entry(id)?.closing != nil }) }),
            !send(numbers.next(event))
          {
            break
          }
          Thread.sleep(forTimeInterval: 0.1)
        }
      }
      // Ended, however it ended: its program asked (end), went away, or the app is quitting. Gone: said so at once, so
      // the requests it left unread on its connection aren't carried out after it.
      _ = sessions.update(id) { entry in if entry.closing == nil { entry.closing = "gone" } }
      let asked = sessions.entry(id)
      let reason = asked?.closing ?? "gone"
      // The app quitting waits for its recordings, labels and all, as long as they take (its window says so).
      let (files, onEnd) = closeSession(id)
      // The window its program's --show opened, or that it asked to close, closed as it ends (as close would, so not
      // one the person turned to, nor while another program uses it).
      if request.closeAtEnd == true || asked?.closeAtEnd == true, reason != "app-quit", sessions.all.isEmpty,
        recordingsNow.isEmpty
      {
        _ = onClose?()
      }
      var last = ControlReply(ok: true)
      last.event = "session.closed"
      last.reason = reason
      last.ref = asked?.closingRef
      last.files = files
      last.onEnd = onEnd
      return numbers.next(last)
    }

    /// A session's requests, written on its connection after the one that made it: read and answered there as the
    /// session protocol has it (`SessionInput`), a thread of their own beside its events. `end`, or the input's end
    /// (the program having closed its sending side), ends the session; the program gone, it's gone.
    private func listen(
      to connection: ControlConnection, in id: UUID, asked opening: ControlRequest,
      send: @escaping (ControlReply) -> Bool
    ) {
      guard let lines = connection.lines() else { return }
      let name = opening.name
      let thread = Thread { [self] in
        defer { lines.close() }
        let over = { self.sessions.entry(id).map { $0.closing != nil } ?? true }
        let ending = SessionInput.run(
          next: { lines.next(cancelled: over) },
          peek: { lines.peek() },
          prepare: { request in
            request.session = id.uuidString
            if request.name == nil { request.name = name }
            if request.wait == nil { request.wait = opening.wait }
            if let output = request.output { request.output = SessionInput.absolute(output, from: opening.cwd) }
          },
          carry: { request in
            guard !over(), connection.isOpen() else {  // gone: what it left unread isn't carried out
              var ended = ControlReply.failure("The session has ended.", code: .cancelled)
              ended.ref = request.ref
              return ended
            }
            return self.handle(request, cancelled: { !connection.isOpen() || over() }, send: send)
          },
          out: { _ = send($0) },
          start: { request in
            guard !over(), connection.isOpen() else { return nil }  // carried, and refused there
            return self.start(request, cancelled: { !connection.isOpen() || over() })
          })
        _ = self.sessions.update(id) { entry in
          guard entry.closing == nil else { return }
          entry.closing = ending.asked || connection.isOpen() ? "ended" : "gone"
          entry.closingRef = ending.ref
        }
      }
      thread.name = "tinySA Screen session requests"
      thread.start()
    }
  #else
    /// No program's session in the store edition.
    private func newSession(
      _ request: ControlRequest, cancelled: () -> Bool, send: @escaping (ControlReply) -> Bool,
      connection: ControlConnection?
    ) -> ControlReply { .failure("No sessions here.", code: .unavailable) }
  #endif

  /// How a session ends, however it ends: its recordings saved (their labels waited for, however long a busy Mac
  /// takes), the peaks it follows let go of, its end commands sent while it still holds the analyzer (no other
  /// program comes between), a pause it left on the analyzer resumed, then it leaves the list. The files saved and the
  /// end commands sent.
  @discardableResult
  public func closeSession(_ id: UUID) -> (files: [String], onEnd: [String]) {
    let running = lock.locked { () -> [ProgramRecording] in
      closedSessions.insert(id)  // in the same step: a recording of it beginning now isn't added after this
      let mine = programRecordings.values.filter { $0.session == id }
      for recording in mine { programRecordings[recording.key] = nil }
      return mine
    }
    var files: [String] = []
    for recording in running {
      let reply = finish(recording)
      if reply.ok, let file = reply.file { files.append(file) }
    }
    // A `record` of its still under way stops as its session ends and is saved too: waited for, however long its GIF
    // takes, its GIF among the files, before the end commands go.
    files += recordsSaved(where: { $0.session == id })
    stopFollowing(id)
    lock.locked { tracing.removeValue(forKey: id)?.stopped = true }
    let entry = sessions.entry(id)
    let lines = entry.map { $0.ended ? [] : $0.onEnd } ?? []  // ended by the window: sent then already
    var sent: [String] = []
    if !lines.isEmpty, lines.allSatisfy({ AnalyzerConsole.problem(with: $0) == nil }),
      case .success(let run) = session.console(lines)
    {
      sent = run.sent.map(\.command)
    }
    // Said in the Mac's log too, so how a session left the analyzer can be told afterwards.
    let name = entry?.name ?? "A session"
    let why = entry?.closing ?? "ended"
    if !lines.isEmpty {
      Self.log.notice(
        "\(name, privacy: .public) ended (\(why, privacy: .public)): its end commands \(sent == lines ? "sent" : "sent in part", privacy: .public): \(sent.joined(separator: "; "), privacy: .public)"
      )
    } else {
      Self.log.notice("\(name, privacy: .public) ended (\(why, privacy: .public)), no end commands")
    }
    restartIfPaused(by: id, name: entry?.name)
    _ = sessions.remove(id)
    lock.locked {
      _ = settingReference.remove(id)
      _ = settingAttenuation.remove(id)
    }
    syncHold()
    return (files, sent)
  }

  /// Whether the analyzer swept as each session first sent it commands (its own `status`, asked then): a session that
  /// leaves it paused (pause, waitscan, wait, scan, a single trigger, the PAUSE key) has it sweeping again as it ends;
  /// one the person (or a program before) had paused is left so.
  private var sweepingAtStart: [UUID: Bool] = [:]

  /// The analyzer sweeping again as a session that paused it ends, its traces kept: `menu 1` (the top menu's PAUSE, a
  /// toggle) only once `status` says Paused, never `resume` (which starts the max holds and averages over). A number
  /// keypad open refuses it: closed first (its erase key changes nothing). A name's keypad is left alone, and said.
  private func restartIfPaused(by id: UUID, name: String?) {
    guard lock.locked({ sweepingAtStart.removeValue(forKey: id) }) == true else { return }
    func status() -> String? {
      guard case .success(let run) = session.console(["status"]), run.stopped == nil else { return nil }
      return run.sent.first?.reply
    }
    guard let before = status(), before.localizedCaseInsensitiveContains("paused") else { return }
    var pressed = session.console(["menu 1"])
    if case .success(let run) = pressed, run.stopped?.code == .keypad {
      _ = escape(cancelled: { false })
      pressed = session.console(["menu 1"])
    }
    let who = name ?? "A program"
    if status()?.localizedCaseInsensitiveContains("resumed") == true {
      announce?("\(who) left the tinySA paused. Sweeping resumed, and the traces were kept.")
    } else {
      announce?("\(who) left the tinySA paused. Couldn't resume sweeping. Close any keypad open on the tinySA.")
    }
  }

  /// A session asks to end (`end`): its connection ends it (`closeSession`) and says session.closed, with this
  /// request's ref; the reply comes once it has. The command line's own session (no connection) ends here.
  private func endSession(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    guard let mine = request.session.flatMap(UUID.init(uuidString:)), sessions.entry(mine) != nil else {
      return .failure("end works only in a session. This one may have ended already.", code: .usage)
    }
    _ = sessions.update(mine) { entry in
      if entry.closing == nil {
        entry.closing = "ended"
        entry.closingRef = request.ref
      }
    }
    var reply = ControlReply(ok: true)
    if lock.locked({ localSessions.contains(mine) }) {
      let (files, onEnd) = closeLocalSession(mine.uuidString)
      reply.files = files
      reply.onEnd = onEnd
      return reply
    }
    while sessions.entry(mine) != nil, !cancelled() { Thread.sleep(forTimeInterval: 0.05) }
    return reply
  }

  /// A session's first line: what it talks to (the protocol's version, the app's), the session made, and who holds the
  /// analyzer as it begins (`holder`, as everywhere: this session with its hold, another program's, or none).
  public func hello(session: String) -> ControlReply {
    var line = ControlReply(ok: true)
    line.type = "hello"
    line.`protocol` = ControlReply.protocolVersion
    line.version = version
    line.build = build
    line.app = isApp
    line.session = session
    line.holder = sessions.holder?.holder
    line.features = Self.features
    line.commands = Self.commands
    line.events = ControlReply.events.sorted()
    return line
  }

  /// The command line alone (no app): what the analyzer's set-up is, read once as a program's session opens, before its
  /// hello, the way programs' reads go (between sweeps over the live screen), so setting up first never reads in the
  /// middle of the program's work: such a read cut the sweep being measured, and held the work past the sweep it was
  /// asked in. The app knows the set-up already (the window reads it).
  public func learnSetUpBeforeASession() {
    guard !isApp, setup.state.traces == nil, !setup.readFailedLately else { return }
    let deadline = Date().addingTimeInterval(5)
    while Self.stillFinding(session.status), Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
    let status = session.status
    guard status.tunable, status.feeder == nil, status.note == nil else { return }
    _ = setup.readBetweenSweeps()
  }

  /// Whether the session is still finding the analyzer as the command line starts ("Starting…": a note, no cause yet):
  /// not once it's live (an original tinySA or a feeder's pictures too, which aren't set up), nor once it says why
  /// there's none (not on USB, another program's, not answering), which nothing waits out.
  static func stillFinding(_ status: Status) -> Bool { status.note != nil && status.why == nil }

  /// A session the command line keeps itself (no app open): registered as the app registers one, so its purpose, end
  /// commands, recordings and hold work the same. Its id, for its requests.
  public func openLocalSession(name: String, pid: Int32, purpose: String?, hold: Bool) -> String {
    let entry = Sessions.Entry(id: UUID(), name: name, pid: pid, purpose: purpose, holds: hold)
    sessions.add(entry)
    lock.locked { _ = localSessions.insert(entry.id) }
    syncHold()
    return entry.id.uuidString
  }

  /// Sessions this process keeps for itself (the command line's own): no connection to end them.
  private var localSessions: Set<UUID> = []

  /// The analyzer kept from programs that ask to borrow it (`~/.tinysa-busy`) while a session holds it, the app's
  /// window open or not: the borrower waits, and the holder is told it's asked for.
  private func syncHold() {
    let holder = sessions.holder
    session.keepsAnalyzer = holder != nil
    session.quiet = holder?.quiet == true  // a holder's quiet ends with its hold
  }

  #if !STORE_EDITION
    /// Programs that asked to borrow the analyzer, told to each session holding it once each: (process, session).
    private var borrowersTold: Set<String> = []

    /// A program asking to borrow the analyzer while this session holds it: a hold.wanted event, by a program, once.
    private func noteBorrower(for id: UUID) {
      guard let holder = sessions.holder, holder.id == id, let borrower = BorrowRequest.current() else { return }
      let key = "\(borrower.pid) \(id)"
      guard lock.locked({ borrowersTold.insert(key).inserted }) else { return }
      var event = ControlReply(ok: true)
      event.event = "hold.wanted"
      event.by = "program"
      event.note = "\(borrower.name) (process \(borrower.pid)) wants to borrow the tinySA. It waits while you hold it."
      sessions.queue(event, for: id)
    }
  #endif

  /// That session ended: its recordings saved, labels and all, however long they take, its end commands sent. A
  /// Control-C waits for them too: up to 1.7 its labels got 3 s, and a new process's first read takes most of a
  /// minute, so its peaks came without frequencies or levels. A second Control-C quits at once.
  @discardableResult
  public func closeLocalSession(_ id: String) -> (files: [String], onEnd: [String]) {
    guard let mine = UUID(uuidString: id) else { return ([], []) }
    let closed = closeSession(mine)
    lock.locked { _ = localSessions.remove(mine) }
    return closed
  }

  /// What a session is for now, as the window says it.
  private func purpose(_ request: ControlRequest) -> ControlReply {
    guard let id = request.session.flatMap(UUID.init(uuidString:)) else {
      return .failure("purpose works only in a session.", code: .usage)
    }
    guard let text = request.purpose, !text.trimmingCharacters(in: .whitespaces).isEmpty else {
      return .failure("purpose needs words, such as \"step 2 of 9\".", code: .usage)
    }
    guard sessions.update(id, { $0.purpose = text }) else {
      return .failure("No such session. It has ended.", code: .usage)
    }
    // Its recordings that say the purpose: from now on (one with a caption of its own keeps it).
    let now = Date()
    for recording in lock.locked({
      programRecordings.values.filter { $0.session == id && $0.request.caption == "purpose" }
    }) {
      recording.notePurpose(text, at: now)
    }
    return ControlReply(ok: true)
  }

  /// A note in the session's recordings running now: listed in each one's reply (record-stop's), and in its GIF's
  /// comment.
  private func mark(_ request: ControlRequest) -> ControlReply {
    guard let id = request.session.flatMap(UUID.init(uuidString:)), sessions.entry(id) != nil else {
      return .failure("mark works only in a session. It notes a moment in the session's recordings.", code: .usage)
    }
    guard let text = request.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
      var missing = ControlReply.failure("mark needs words, such as \"transmitter on\".", code: .usage)
      missing.field = "text"
      return missing
    }
    let now = Date()
    let running = lock.locked { programRecordings.values.filter { $0.session == id } }
    for recording in running { recording.mark(text, at: now) }
    var reply = ControlReply(ok: true)
    reply.note =
      running.isEmpty
      ? "No recording is running in this session, so nothing was marked." : "Marked in \(running.count) recording(s)."
    return reply
  }

  /// Console commands to send when the session ends, however it ends: the analyzer put back as the program wants it.
  private func onEnd(_ request: ControlRequest) -> ControlReply {
    guard let id = request.session.flatMap(UUID.init(uuidString:)) else {
      return .failure("on-end works only in a session.", code: .usage)
    }
    let lines = (request.lines ?? []).map { $0.trimmingCharacters(in: .whitespaces) }
    for line in lines {
      if let problem = AnalyzerConsole.problem(with: line) {
        var reply = ControlReply.failure(problem, code: .refused)
        reply.command = line
        return reply
      }
    }
    guard sessions.update(id, { $0.onEnd = lines }) else {
      return .failure("No such session. It has ended.", code: .usage)
    }
    return ControlReply(ok: true)
  }

  /// How often a picture is taken while there's no live screen: set with sweeps or every (either, both, or 0 and 0
  /// for never), or just read. The reply says the rate and what the last picture cost.
  private func picture(_ request: ControlRequest) -> ControlReply {
    if let live = request.live {
      let mine = request.session.flatMap(UUID.init(uuidString:))
      guard let mine, let holder = sessions.holder, holder.id == mine else {
        return .failure("live: only a session that holds the analyzer can turn the live screen off.", code: .usage)
      }
      _ = sessions.update(mine) { $0.quiet = !live }
      syncHold()
    }
    if request.sweeps != nil || request.every != nil {
      if let sweeps = request.sweeps, sweeps < 0 { return .failure("sweeps: 0 or more", code: .usage) }
      if let every = request.every, every < 0 { return .failure("every: 0 or more seconds", code: .usage) }
      session.pictureRate = (request.sweeps ?? 0, request.every ?? 0)
    }
    if request.live == false, let holder = sessions.holder {
      let rate = session.pictureRate
      let pictures =
        rate.sweeps > 0
        ? (rate.sweeps == 1 ? "a picture after each of its sweeps" : "a picture every \(rate.sweeps) of its sweeps")
        : rate.seconds > 0 ? "a picture every \(rate.seconds.formatted()) s" : "no pictures"
      announce?("\(holder.name) turned off the live screen, with \(pictures).")
    }
    var reply = ControlReply(ok: true)
    let rate = session.pictureRate
    reply.live = !session.quiet
    reply.sweeps = rate.sweeps
    reply.every = rate.seconds
    reply.pictureSeconds = session.lastPictureCost.map { ($0 * 1000).rounded() / 1000 }
    return reply
  }

  private func versionReply() -> ControlReply {
    var reply = ControlReply(ok: true)
    reply.app = isApp
    reply.version = version
    reply.build = build
    reply.`protocol` = ControlReply.protocolVersion
    reply.features = Self.features
    reply.commands = Self.commands
    reply.events = ControlReply.events.sorted()
    return reply
  }

  /// Console commands from another program, sent as typed at the analyzer's console (`AnalyzerConsole`), in order:
  /// each one's reply and times, stopping at one the analyzer refuses. Through the window when it's open, over the
  /// analyzer's USB here otherwise (or borrowed from a program feeding pictures).
  private func send(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    let asked = Date()
    let lines = (request.lines ?? []).map { $0.trimmingCharacters(in: .whitespaces) }
    guard !lines.isEmpty else { return .failure("Give one or more commands, as typed at the tinySA's console.", code: .usage) }
    for line in lines {
      if let problem = AnalyzerConsole.problem(with: line) {
        var reply = ControlReply.failure(problem, code: .refused)
        reply.command = line
        return reply
      }
    }
    if let failure = waitForPicture(cancelled: cancelled) {
      var reply = failure
      reply.code = ControlReply.Code.unavailable.rawValue
      return reply
    }
    // A session's first commands: whether the analyzer sweeps as it begins, to leave it so as it ends.
    if let mine = request.session.flatMap(UUID.init(uuidString:)), sessions.entry(mine) != nil,
      lock.locked({ sweepingAtStart[mine] == nil })
    {
      let sweeping = analyzerSweeping()
      lock.locked { sweepingAtStart[mine] = sweeping ?? false }
    }
    switch session.console(lines, keepGoing: request.keepGoing == true) {
    case .failure(let error):
      return .failure(error.description, code: Self.code(error))
    case .success(let run):
      let went = run.sent.filter { AnalyzerConsole.refusal($0.reply, to: $0.command) == nil }.map(\.command)
      // Another screen put up: its picture taken a moment later, so the window shows it and doesn't keep the graph.
      if let changing = went.last(where: Self.changesScreen), session.status.feeder == nil {
        let session = self.session
        // At once and the paused way: the screen is drawn as the command's reply comes, and no sweep drawing follows to
        // wait for (a wait of a second, then a moment and a half for a drawing, made the form take 4.6 s to show).
        DispatchQueue.global(qos: .userInitiated).async {
          let outcome = session.screenNow(timeout: 10, atOnce: true, noDrawing: true)
          // Timed from the request: how soon the window shows the new screen, in the log with no screen to look at.
          let seconds = String(format: "%.1f", Date().timeIntervalSince(asked))
          if case .success? = outcome {
            Self.pictureLog.info(
              "Picture after a program's command (\(changing, privacy: .public)): \(seconds, privacy: .public) s")
          } else {
            Self.pictureLog.info(
              "No picture after a program's command (\(changing, privacy: .public)) in \(seconds, privacy: .public) s")
          }
        }
      }
      if went.contains(where: AnalyzerSetup.mayChange) {
        // Followed (or read again before it's relied on); and the session's own settings kept from now on.
        setup.followed(went)
        if let mine = request.session.flatMap(UUID.init(uuidString:)) {
          lock.locked {
            _ = settingUpThemselves.insert(mine)
            if went.contains(where: Self.setsReference) { _ = settingReference.insert(mine) }
            if went.contains(where: Self.setsAttenuation) { _ = settingAttenuation.insert(mine) }
          }
        }
      }
      return Self.reply(to: lines, run: run, keepingGoing: request.keepGoing == true)
    }
  }

  /// A send's reply from its run: each command's reply and times (a setting read back with its value), up to the
  /// refusal it stopped at; keeping going, every command in its place, one never answered (held back for a keypad,
  /// no answer in time) listed with why. "ok" only when nothing was refused; the first refusal said on the whole.
  public static func reply(to lines: [String], run: ConsoleRun, keepingGoing: Bool) -> ControlReply {
    var reply = ControlReply(ok: run.stopped == nil && run.refused.isEmpty)
    var sentAt = 0
    reply.replies = lines.indices.compactMap { i -> CommandReply? in
      let refusal = run.refused[i]
      guard sentAt < run.sent.count, run.sent[sentAt].command == lines[i] else {
        guard keepingGoing, let refusal else { return nil }
        var held = CommandReply(command: lines[i], reply: "")
        held.code = refusal.code.rawValue
        held.error = refusal.reason
        return held
      }
      let sent = run.sent[sentAt]
      sentAt += 1
      var one = CommandReply(command: sent.command, reply: sent.reply, t0: seconds(sent.t0), t1: seconds(sent.t1))
      one.value = value(of: sent.reply, to: sent.command)
      if let numbers = numbers(in: sent.reply, to: sent.command) {
        one.values = numbers.values
        if numbers.columns > 1 { one.columns = numbers.columns }
      }
      one.code = refusal?.code.rawValue
      one.error = refusal?.reason
      return one
    }
    reply.t0 = run.sent.first.map { seconds($0.t0) }
    reply.t1 = run.sent.last.map { seconds($0.t1) }
    let first = run.stopped ?? run.refused.min { $0.key < $1.key }.map { ($0.key, $0.value.code, $0.value.reason) }
    if let first {
      reply.error = first.2
      reply.code = first.1.rawValue
      reply.command = lines[first.0]
    }
    return reply
  }

  /// The numbers a reply lists for `data` (levels), `frequencies` (hertz) and `scan` (its columns, a line a point): all
  /// of them in order, and how many a line. Nil for another command, or a reply that isn't all numbers.
  public static func numbers(in reply: String, to command: String) -> (values: [Double], columns: Int)? {
    guard ["data", "frequencies", "scan"].contains(command.split(separator: " ").first?.lowercased() ?? "") else {
      return nil
    }
    var values: [Double] = []
    var columns: Int?
    for line in reply.split(whereSeparator: \.isNewline) {
      let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
      guard !words.isEmpty else { continue }
      let numbers = words.compactMap { Double($0) }
      guard numbers.count == words.count, columns == nil || columns == numbers.count else { return nil }
      columns = numbers.count
      values += numbers
    }
    guard let columns, !values.isEmpty else { return nil }
    return (values, columns)
  }

  /// A setting read back, the command alone (`rbw`, `sweeptime`): the analyzer says its usage, then what it's set to.
  /// That value, without the usage; nil for any other reply.
  static func value(of reply: String, to command: String) -> String? {
    guard !command.trimmingCharacters(in: .whitespaces).contains(" ") else { return nil }
    let lines = reply.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    guard lines.count >= 2, lines[0].lowercased().hasPrefix("usage:") else { return nil }
    return lines.dropFirst().joined(separator: "\n")
  }

  /// Whether the analyzer sweeps now, as its own `status` says ("Resumed" or "Paused"): nil when it can't be asked
  /// here without borrowing it from a feeding program, or doesn't say.
  private func analyzerSweeping() -> Bool? {
    guard session.status.feeder == nil, session.status.instrument == .tinySA,
      case .success(let run) = session.console(["status"]), run.stopped == nil, let reply = run.sent.first?.reply
    else { return nil }
    if reply.localizedCaseInsensitiveContains("resumed") { return true }
    if reply.localizedCaseInsensitiveContains("paused") { return false }
    return nil
  }

  /// How long Escape looks again for a touch to be taken up before going on (the graph back after the browser's X
  /// came 1.5 to 2.7 s after the touch on a tinySA Ultra+).
  static let touchPatience: TimeInterval = 4

  /// The window's "back to the main screen", for programs: the analyzer's own touches, a number keypad's erase key or
  /// beside a menu, until its graph shows (24 touches and 15 s at most). After a touch the screen is captured at once,
  /// and again until the part touched has changed (`touchPatience` at most): the analyzer takes a touch up in its own
  /// time, and a picture from before that would be touched again (a second X on the file browser lands on the graph's
  /// stop frequency). A screen caught between two right after a touch is looked at again too, not taken for one
  /// Escape can't close.
  private func escape(cancelled: () -> Bool) -> ControlReply {
    if let failure = waitForPicture(cancelled: cancelled) {
      var reply = failure
      reply.code = ControlReply.Code.unavailable.rawValue
      return reply
    }
    guard session.status.controllable else {
      return .failure("Touches don't reach the tinySA now: \(session.status.note ?? "the program that has it doesn't pass them on")", code: .unavailable)
    }
    let started = Date()
    let t0 = Date()
    var touches = 0
    var menusClosed = 0  // menus closed by the console's `menu`, no touch
    var nameCleared = false  // the name keyboard's name cleared (its ← held): the next ← closes it
    var versionTouched = false  // the Version screen touched: once, never again
    var touched: (state: ScreenState, part: [UInt32], at: Date)?
    while true {
      // The screen now: over USB a capture, at once after a touch (what a touch leaves may draw nothing a capture could
      // go with for seconds, the graph after the file browser's X among them); from a feeder its latest picture.
      let screen: Snapshot
      let time: Date
      switch session.screenNow(atOnce: touched != nil) {
      case .some(.success(let now)):
        screen = now
        time = Date()
      case .some(.failure(let error)):
        return .failure(error.description, code: Self.code(error))
      case .none:
        session.drainFrames()  // a feeder's latest picture stored
        guard let (latest, at) = session.recorder.latestSnapshot() else {
          return .failure("No picture yet", code: .unavailable)
        }
        screen = latest
        time = at
      }
      let state = ScreenState.of(screen, tinySA: session.status.instrument != .nanoVNA)
      if let last = touched, Date().timeIntervalSince(last.at) < Self.touchPatience,
        state == .other || state == .form || last.state.touchedPart(of: screen) == last.part
      {
        if cancelled() { return .failure("Cancelled", code: .cancelled) }
        Thread.sleep(forTimeInterval: 0.3)  // not taken up yet, or between two screens: looked at again, not touched
        continue
      }
      switch state {
      case .graph:
        var reply = ControlReply(ok: true)
        reply.note =
          touches > 0
          ? "Back on the graph after \(touches) touch\(touches == 1 ? "" : "es")"
          : menusClosed > 0 ? "Back on the graph, the menu closed" : "Nothing to close on the tinySA"
        reply.t0 = Self.seconds(t0)
        reply.t1 = Self.seconds(Date())
        return reply
      case .form:
        return .failure("Escape can't close this screen on the tinySA. Close it on the tinySA.", code: .failed)
      case .other where versionTouched:
        return .failure("The tinySA is still showing another screen. Close it on the tinySA.", code: .keypad)
      case .other where state.escapeTouch(on: screen) == nil:
        return .failure("Escape can't close this screen on the tinySA. Close it on the tinySA.", code: .keypad)
      case .numberKeypad, .nameKeyboard, .fileBrowser, .fileError, .menu, .other:
        if touches >= 24 || Date().timeIntervalSince(started) > 15 {
          return .failure("The tinySA is still showing another screen. Close it on the tinySA.", code: .failed)
        }
        // The Version screen, the one screen with no graph Escape knows: touched once, as any touch closes it.
        if state == .other { versionTouched = true }
        if cancelled() { return .failure("Cancelled", code: .cancelled) }
        // A menu on a tinySA Ultra whose `menu` alone closes it: closed by the console, no touch, so it closes while
        // the display is locked (DISPLAY › LOCK DISPLAY), where touches do nothing.
        if state == .menu, session.status.feeder == nil,
          AnalyzerSetup.closesMenuByCommand(firmware: session.analyzer?.firmware),
          case .success(let run) = session.console(["menu"]), run.stopped == nil
        {
          menusClosed += 1
          touched = (state, state.touchedPart(of: screen), Date())
          Thread.sleep(forTimeInterval: 0.4)
          continue
        }
        guard let touch = state.escapeTouch(on: screen, cleared: nameCleared) else {
          return .failure("Nothing to tap", code: .failed)
        }
        session.touch(x: touch.x, y: touch.y)
        if touch.long { Thread.sleep(forTimeInterval: ScreenState.longPress) }  // held down: a long press
        session.release(x: touch.x, y: touch.y)
        if state == .nameKeyboard { nameCleared = touch.long || nameCleared } else { nameCleared = false }
        touches += 1
        touched = (state, state.touchedPart(of: screen), Date())
        // The touch done and drawn: over USB the next capture comes after it (queued behind it); from a feeder, a
        // newer picture (2.5 s at most).
        Thread.sleep(forTimeInterval: 0.4)
        if session.status.feeder != nil {
          let deadline = Date().addingTimeInterval(2.5)
          while Date() < deadline, (session.recorder.latestSnapshot()?.1 ?? .distantPast) <= time {
            Thread.sleep(forTimeInterval: 0.05)
          }
        }
      }
    }
  }

  /// A reply's time: seconds since 1970, to the millisecond.
  static func seconds(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() / 1000 }

  /// The code for a failure the session reports.
  static func code(_ error: AnalyzerError) -> ControlReply.Code {
    switch error {
    case .unavailable(let reason):
      if reason.contains("keypad") { return .keypad }
      return .unavailable
    case .failed(let reason):
      if reason.contains("in time") || reason.contains("busy for") { return .timeout }
      return .failed
    }
  }

  // MARK: Commands

  /// A recording for its seconds, or until `stopped` says to stop early: its GIF saved either way, the span of its own
  /// put back first. Its asker gone meanwhile (its program ended, its session closed, the app quitting), it stops there
  /// and is saved with what it recorded, as a recording from `record-start` is. Cancelled before it began, nothing is
  /// recorded.
  private func record(
    _ request: ControlRequest, cancelled: () -> Bool, stopped: () -> Bool = { false }
  ) -> ControlReply {
    guard let seconds = request.seconds, seconds >= 1 else { return .failure("Record for at least 1 second.", code: .usage) }
    let output: URL
    switch Self.output(request.output) {
    case .success(let url): output = url
    case .failure(let message): return message
    }
    if let problem = Self.playingProblem(request) { return problem }
    let target: SweepRange?
    switch Self.span(request) {
    case .success(let span): target = span
    case .failure(let message): return message
    }
    if let failure = waitForPicture(cancelled: { cancelled() || stopped() }) { return failure }
    var notes: [String] = []
    // A span of its own: set, held against other requests until put back, and a whole sweep of it drawn first.
    var lease: UUID?
    var restore: SweepRange?
    if let target {
      switch takeSpan() {
      case .success(let token): lease = token
      case .failure(let message): return message
      }
      switch session.sweep(target) {
      case .failure(let error):
        giveBackSpan(lease)
        return .failure("Couldn't set the span. \(error)", code: Self.code(error))
      case .success(let change):
        if request.restore ?? true, !change.before.isSet(on: change.after) { restore = change.before }
        notes.append("Set the span to \(change.after.label).")
      }
      waitForFrames(after: Date(), count: 2, cancelled: { cancelled() || stopped() })
    }
    /// The span put back (on every way out), and what came of it in the notes.
    func putBack() {
      if let spanToRestore = restore {
        restore = nil
        switch session.sweep(spanToRestore) {
        case .success: notes.append("Set the span back to \(spanToRestore.label).")
        case .failure(let error):
          notes.append("Couldn't set the span back to \(spanToRestore.label). \(error)")
          announce?("Couldn't set the span back to \(spanToRestore.label). \(error)")
        }
      }
      giveBackSpan(lease)
      lease = nil
    }
    defer { putBack() }
    if stopped() { return .failure(Self.stoppedBeforeItBegan, code: .cancelled) }
    if cancelled() { return .failure("Cancelled", code: .cancelled) }  // gone before it began: nothing recorded
    var clean: CleanStart?
    if request.cleanStart == true {
      let started = cleanStart(for: request, cancelled: { cancelled() || stopped() })
      clean = started
      notes += started.notes
      if stopped() { return .failure(Self.stoppedBeforeItBegan, code: .cancelled) }
      if cancelled() { return .failure("Cancelled", code: .cancelled) }
      if let refusal = started.refused { return refusal }
    }
    let recording = begin(request, id: "record \(UUID().uuidString.prefix(8))", output: output, seconds: seconds)
    // Stopped as it began: let go, nothing recorded, as before it began.
    if stopped() {
      discard(recording)
      return .failure(Self.stoppedBeforeItBegan, code: .cancelled)
    }
    let scope = request.session.flatMap(UUID.init(uuidString:))
    let underWay = RecordUnderWay(session: scope)
    lock.locked { recordsUnderWay[ObjectIdentifier(underWay)] = underWay }
    defer {
      lock.locked { recordsUnderWay[ObjectIdentifier(underWay)] = nil }
      underWay.over.leave()
    }
    var lastNote: String?
    var end = recording.began.addingTimeInterval(seconds)
    var askerGone = false
    while Date() < end {
      // Asked to stop early (before going away, as a first Control-C does), or its asker gone (its program ended, its
      // session closed, the app quitting): stopped and saved with what it recorded.
      let stop = stopped()
      askerGone = !stop && (cancelled() || lock.locked { underWay.stopAsked })
      if stop || askerGone {
        end = Date()
        let elapsed = (end.timeIntervalSince(recording.began) * 10).rounded() / 10
        notes.append("Stopped at \(elapsed) s of the \(Int(seconds)) s asked for.")
        break
      }
      let note = session.status.note
      if note != lastNote {
        if let note { notes.append("\(Self.clock(Date())): \(note)") }
        else if lastNote != nil { notes.append("\(Self.clock(Date())): The picture came back.") }
        lastNote = note
      }
      Thread.sleep(forTimeInterval: min(0.1, max(0, end.timeIntervalSinceNow)))
    }
    // Over: levels that come now (the span put back first takes a sweep) are held only for sweeps it shows.
    recording.stopLevels()
    putBack()
    let reply: ControlReply
    if askerGone {
      // Nobody waits for the reply, so `cancelled` doesn't cut the wait for the screen's labels short: as long as a
      // session's end gives a recording from `record-start`, the app quitting too (its window says it's saving).
      reply = finish(recording, at: end, notes: notes)
    } else {
      reply = finish(recording, at: end, notes: notes, cancelled: cancelled)
    }
    if reply.ok { lock.locked { underWay.file = reply.file } }
    var answer = reply
    if answer.ok { clean?.put(in: &answer) }
    return answer
  }

  /// What a clean start did, for the recording's reply: the traces shown that were cleared (nil when they couldn't be),
  /// whether a quiet spell came first and how long it was waited for (nil when no sweep was read for one), and notes.
  /// With `refused`, the recording isn't begun, for that reason: another program took the hold meanwhile, say.
  struct CleanStart {
    var cleared: [Int]?
    var quiet: Bool?
    var waited: Double?
    var notes: [String] = []
    var refused: ControlReply?

    func put(in reply: inout ControlReply) {
      reply.tracesCleared = cleared
      reply.quiet = quiet
      reply.quietWaited = waited
    }
  }

  /// Why the analyzer draws no sweep of its own: paused, or waiting for its trigger.
  enum Stillness { case paused, armed }

  /// A recording that starts clean (`cleanStart`), just before it begins. First a quiet spell on the live trace waited
  /// for (`QuietSpell`), unless asked not to, or the analyzer is paused or waits for its trigger (no sweep to wait on).
  /// Then the request let change the analyzer again (`admission`), as it was when it came: another program may have
  /// taken the hold meanwhile, or the person kept the analyzer or began recording. Then the analyzer's held traces
  /// started over (`SetupKeeper.startHoldsOver`), and the screen as the first sweep after that drew it, captured whole
  /// onto the Mac's copy and kept as a frame: the recording's first. Captured whole, because the live screen is off for
  /// the command and the analyzer redraws only what changed on its own screen, so its drawings alone could leave cells
  /// of the old traces in the copy. The notes say why the traces couldn't be cleared, and when the first frames may
  /// still show what they held.
  private func cleanStart(for request: ControlRequest, cancelled: () -> Bool) -> CleanStart {
    let status = session.status
    let didnt = "Didn't clear the tinySA's traces."
    if let feeder = status.feeder { return CleanStart(notes: ["\(didnt) \(feeder) is using the tinySA."]) }
    guard status.tunable, status.instrument != .nanoVNA else {
      return CleanStart(notes: ["\(didnt) Starting clean works only on a tinySA Ultra connected to this Mac."])
    }
    acquireLive()
    defer { releaseLive() }
    var outcome = CleanStart()
    let asked = Date()
    let spell = request.quietFor ?? QuietSpell.seconds
    let limit = request.quietWait ?? QuietSpell.longest
    var still: Stillness?
    var wait: (came: Bool, sweeps: Int, problem: String?)?
    // The time spent waiting for quiet spells (`quietWaited`), and apart from it the time held back meanwhile.
    var waitedForQuiet: TimeInterval = 0
    var held: (seconds: TimeInterval, by: Sessions.WaitingFor?)?
    let unreadable = "Couldn't read the tinySA's sweeps to wait for a quiet spell."
    while true {
      still = stillness()
      wait = nil
      if spell > 0, limit > 0, still == nil, !setup.keypadShown {
        let name = request.session.flatMap(UUID.init(uuidString:)).flatMap(sessions.entry)?.name ?? request.name
        announce?("Waiting for a quiet moment to record for \(name ?? "another program")…")
        let began = Date()
        let quiet = waitForQuiet(
          QuietSpell(seconds: spell, below: request.quietBelow), within: limit, cancelled: cancelled)
        waitedForQuiet += Date().timeIntervalSince(began)
        wait = quiet
        if let problem = quiet.problem {  // said once, as the last wait found it
          outcome.notes.removeAll { $0.hasPrefix(unreadable) }
          outcome.notes.append("\(unreadable) \(problem)")
        }
        if cancelled() { return outcome }
        if session.paused { still = .paused }  // paused meanwhile, as a read found
      }
      // Let change the analyzer again, as the request was when it came: waited for, or refused, as it would be now.
      // After a wait, the quiet spell is waited for again.
      let before = Date()
      let admitted = admission(request, cancelled: cancelled)
      if let refusal = admitted.refusal {
        outcome.refused = refusal
        return outcome
      }
      if !admitted.waited { break }
      held = ((held?.seconds ?? 0) + Date().timeIntervalSince(before), admitted.heldBy ?? held?.by)
      Self.log.notice("clean start: waited to change the tinySA, so the quiet spell is waited for again")
    }
    // Whether a quiet spell came, as the sweeps read said: nothing said when none was read, nor when a read failed.
    if let wait, wait.sweeps > 0 {
      outcome.quiet = wait.problem == nil ? wait.came : nil
      outcome.waited = Self.tenths(waitedForQuiet)
    }
    if let held { outcome.notes.append(Self.heldBack(held.seconds, by: held.by)) }
    switch setup.startHoldsOver(for: "a program's clean start") {
    case .failed(let why):
      outcome.notes.append("\(didnt) \(why)")
      return outcome
    case .started(let traces, _): outcome.cleared = traces
    }
    guard outcome.cleared?.isEmpty == false else { return outcome }
    switch still {
    case .paused?:
      outcome.notes.append("The tinySA is paused, so its traces clear with its next sweep.")
      return outcome
    case .armed?:
      outcome.notes.append("The tinySA waits for its trigger, so its traces clear with its next sweep.")
      return outcome
    case nil: break
    }
    if session.quiet {
      outcome.notes.append(
        "The live screen is off for the session's hold, so the first frames may show the traces uncleared.")
      return outcome
    }
    guard case .success(let screen)? = session.screenNow(timeout: 15) else {
      outcome.notes.append(
        "The tinySA drew no sweep after its traces were cleared, so the first frames may show them uncleared.")
      return outcome
    }
    // That picture kept as a frame (once the screen rests a moment), for `begin` to start from: waited for however
    // long a busy Mac takes to store it (up to 1.7, 1 s, and the GIF could begin with the screen from before the
    // clear), while the picture comes, half a minute at most, said when it didn't come.
    let captured = Date()
    var stored = false
    while !cancelled(), session.status.note == nil, Date().timeIntervalSince(captured) < 30 {
      session.drainFrames()
      if let latest = session.recorder.latestSnapshot(), latest.time >= captured || latest.snapshot == screen {
        stored = true
        break
      }
      Thread.sleep(forTimeInterval: 0.02)
    }
    if !stored, !cancelled() {
      outcome.notes.append(
        "The picture after the traces were cleared wasn't stored in time, so the first frames may show them uncleared.")
    }
    Self.log.notice(
      "clean start: traces \(outcome.cleared?.map(String.init).joined(separator: ", ") ?? "", privacy: .public) cleared, the screen captured after a fresh sweep, \(Date().timeIntervalSince(asked), format: .fixed(precision: 2)) s after it was asked"
    )
    return outcome
  }

  /// Seconds to a tenth, as replies give them.
  static func tenths(_ seconds: TimeInterval) -> Double { (seconds * 10).rounded() / 10 }

  /// A clean start's note when it was held back after its quiet spell, for how long and by what: its `quietWaited`
  /// counts only the waits for quiet.
  static func heldBack(_ seconds: TimeInterval, by why: Sessions.WaitingFor?) -> String {
    let waited = "Waited \(String(format: "%g", tenths(seconds))) s"
    switch why {
    case .person?: return "\(waited) while the person using \(Edition.name) kept the tinySA to themselves."
    case .recording?: return "\(waited) while the person using \(Edition.name) recorded."
    case .holder(let name)?: return "\(waited) while \(name) held the tinySA."
    case nil: return "\(waited) for other programs' changes to the tinySA."
    }
  }

  /// Whether the analyzer draws no sweep of its own: paused, as its `status` says now (as last known when it doesn't
  /// answer), or waiting for its trigger, as its panel last showed. A `status` runs beside the sweep and cuts nothing.
  private func stillness() -> Stillness? {
    let known = setup.state
    let said = (try? session.console(["status"]).get())?.sent.first?.reply.lowercased()
    let paused =
      said.map { $0.contains("paused") }
      ?? (session.paused || known.paused == true || known.panel?.paused == true)
    if paused { return .paused }
    return known.panel?.armed == true ? .armed : nil
  }

  /// A quiet spell waited for, each sweep's levels read as the live screen draws it (`waitscan 1`, then `data 2`), for
  /// `within` seconds at most: whether it came, how many sweeps were read, or why they couldn't be. A read that finds
  /// the analyzer paused (the person paused it) ends the wait: no sweep comes to wait on.
  private func waitForQuiet(_ spell: QuietSpell, within limit: TimeInterval, cancelled: () -> Bool)
    -> (came: Bool, sweeps: Int, problem: String?)
  {
    var spell = spell
    let deadline = Date().addingTimeInterval(limit)
    var sweeps = 0
    var loudest: (level: Double, floor: Double)?
    // The last sweep read, by its number over the live screen: one further on than the next means sweeps went unread.
    var lastRead: Int?
    var unread = 0
    defer {
      let heard = loudest.map { String(format: ", the last signal %.1f dBm over a floor of %.1f", $0.level, $0.floor) } ?? ""
      let read = "\(sweeps) sweeps read for a quiet spell of \(spell.seconds) s, \(unread) gone by unread\(heard)"
      Self.log.notice("clean start: \(read, privacy: .public)")
    }
    while Date() < deadline, !cancelled(), !session.paused {
      switch session.console(["waitscan 1", "data 2"]) {
      case .failure(let error): return (false, sweeps, error.description)
      case .success(let run):
        guard run.stopped == nil, run.sent.count == 2, let levels = LevelHold.levels(run.sent[1].reply) else {
          return (false, sweeps, run.stopped?.reason ?? "The tinySA didn't answer.")
        }
        sweeps += 1
        // The sweep's own times over the live screen (the one read), else the wait's (the one it ran).
        let timing = run.sent[1].sweep != nil ? run.sent[1] : run.sent[0]
        if let signal = QuietSpell.signal(in: levels, below: spell.below) {
          loudest = (signal.level, QuietSpell.floor(levels))
        }
        let number = run.sent[1].sweep
        let missed = number.flatMap { now in lastRead.map { now - $0 - 1 } } ?? 0
        unread += max(missed, 0)
        lastRead = number ?? lastRead
        if spell.add(levels, from: timing.t0, to: timing.t1, afterUnread: missed > 0) { return (true, sweeps, nil) }
      }
    }
    return (false, sweeps, nil)
  }

  /// A recording from now until `record-stop` (or the session's end), its GIF made then: no limit on how long, and
  /// several at once, each by its own id (given, or made). Only looks: the analyzer isn't asked anything for it, unless
  /// it starts clean. Then `stopped` (the command line's first Control-C) ends the wait before it, and nothing is
  /// recorded.
  private func recordStart(_ request: ControlRequest, cancelled: () -> Bool, stopped: () -> Bool = { false })
    -> ControlReply
  {
    let output: URL
    switch Self.output(request.output) {
    case .success(let url): output = url
    case .failure(let message): return message
    }
    if let problem = Self.playingProblem(request) { return problem }
    let id = request.id ?? String(UUID().uuidString.prefix(8)).lowercased()
    let scope = request.session.flatMap(UUID.init(uuidString:))
    let clash = lock.locked {
      programRecordings[ProgramRecording.key(scope, id)] != nil || programRecordings.values.contains { $0.output == output }
    }
    if clash { return .failure("A recording with the id \(id) or the file \(output.path) is already running.", code: .usage) }
    if let failure = waitForPicture(cancelled: cancelled) { return failure }
    // Frames wanted from the clean start on (the command line's own session is quiet for commands): `begin` keeps the
    // live screen on from there.
    acquireLive()
    defer { releaseLive() }
    var clean: CleanStart?
    if request.cleanStart == true {
      let started = cleanStart(for: request, cancelled: { cancelled() || stopped() })
      clean = started
      if stopped() { return .failure(Self.stoppedBeforeItBegan, code: .cancelled) }
      if cancelled() { return .failure("Cancelled", code: .cancelled) }
      if let refusal = started.refused { return refusal }
    }
    let recording = begin(request, id: id, output: output, seconds: nil)
    // Stopped as it began (a Control-C during the clean start's last moments): let go, nothing recorded, as the
    // command line said once the stop was asked.
    if stopped() {
      discard(recording)
      return .failure(Self.stoppedBeforeItBegan, code: .cancelled)
    }
    // Its session closed while it began (the program gone meanwhile): let go, not left running until the app quits.
    let added = lock.locked { () -> Bool in
      if let scope, closedSessions.contains(scope) { return false }
      programRecordings[recording.key] = recording
      return true
    }
    guard added else {
      discard(recording)
      return .failure("The session ended as the recording began. Nothing was recorded.", code: .cancelled)
    }
    var reply = ControlReply(ok: true)
    reply.id = id
    reply.file = output.path
    reply.start = Self.iso(recording.began)
    reply.t0 = Self.seconds(recording.began)
    clean?.put(in: &reply)
    if let notes = clean?.notes, !notes.isEmpty { reply.notes = notes }
    return reply
  }

  /// Stops a recording `record-start` began: its GIF made and saved, and what's in it.
  private func recordStop(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    guard let id = request.id else { return .failure("Give the recording's id.", code: .usage) }
    let key = ProgramRecording.key(request.session.flatMap(UUID.init(uuidString:)), id)
    guard let recording = lock.locked({ programRecordings.removeValue(forKey: key) }) else {
      return .failure("No recording with the id \(id) is running in this session.", code: .usage)
    }
    return finish(recording, cancelled: cancelled)
  }

  /// Whether a quit has programs' work to wait for: a session, a recording or a `record` under way.
  public var busyAtQuit: Bool {
    !sessions.all.isEmpty || lock.locked { !programRecordings.isEmpty || !recordsUnderWay.isEmpty }
  }

  /// Every program's session ended as the app quits: its recordings saved and the commands it left for its end sent
  /// (as its own end would send them), so a program's analyzer is put back as it asked. Waited for however long the
  /// GIFs take, until `stop` says the quit can't wait any more (Quit Now): the end commands of the sessions still
  /// listed are sent then, their GIFs lost.
  public func endSessions(
    reason: String = "app-quit", until stop: () -> Bool = { false }, endCommandsTimeout: TimeInterval = 5
  ) {
    // Each told to end: its connection ends it (recordings saved, end commands sent) and says session.closed.
    for entry in sessions.all { _ = sessions.update(entry.id) { $0.closing = $0.closing ?? reason } }
    // A session of this process's own has no connection to end it: its end commands go with the rest.
    let ending = { self.sessions.all.contains { entry in !self.lock.locked { self.localSessions.contains(entry.id) } } }
    while ending(), !stop() { Thread.sleep(forTimeInterval: 0.05) }
    sendEndCommandsLeft(timeout: endCommandsTimeout)
  }

  /// Any session still listed (stuck, or the quit not waiting for it any more) taken out, its end commands sent at
  /// once, so the analyzer is put back as its program asked even when its GIF is lost.
  public func sendEndCommandsLeft(timeout: TimeInterval = 5) {
    for lines in sessions.removeAll() where !lines.isEmpty {
      guard lines.allSatisfy({ AnalyzerConsole.problem(with: $0) == nil }) else { continue }
      _ = session.console(lines, timeout: timeout)
    }
    syncHold()
  }

  /// Every program's recording stopped and saved: as the app quits. A `record` still under way stops there and is
  /// saved with what it recorded. Waited for however long the GIFs take, until `stop`.
  public func finishRecordings(until stop: () -> Bool = { false }) {
    let running = lock.locked { () -> [ProgramRecording] in
      defer { programRecordings.removeAll() }
      for record in recordsUnderWay.values { record.stopAsked = true }
      return Array(programRecordings.values)
    }
    for recording in running where !stop() { _ = finish(recording, cancelled: stop) }
    _ = recordsSaved(where: { _ in true }, until: stop)
  }

  /// With the window closed and the analyzer on USB here: the screen's scale from what it says of itself (its span,
  /// its trace's reference level and dB a division), so peaks have their numbers at once rather than after the Mac's
  /// text recognition (slow the first time in a new process). Kept with the labels read before (`LabelCache`); once a
  /// span. A feeding program's pictures are read from their labels: its analyzer isn't asked.
  func learnScale() {
    guard !isApp, LabelCache.enabled, session.status.feeder == nil, session.status.instrument == .tinySA,
      let (snapshot, _) = session.recorder.latestSnapshot(), let graph = Graph.find(on: snapshot)
    else { return }
    let print = graph.labelPrint(on: snapshot)
    guard LabelCache.shared.scale(for: print) == nil,
      case .success(let run) = session.console(["sweep", "trace"]), run.stopped == nil, run.sent.count == 2,
      let span = SweepRange(reply: run.sent[0].reply),
      let scale = GraphScale.from(sweep: span, trace: run.sent[1].reply, graph: graph)
    else { return }
    LabelCache.shared.store(scale, for: print)
  }

  /// A clip's peaks, for its GIF and its reply: the clip with them, the look to draw them in, and, as a recording's
  /// reply gives them, every peak held, when they were cleared and how finely they resolve; with the labels unread, no
  /// peaks (unknown, not none). How the labels read ("read", "reading", "unreadable"), and what to say of them.
  struct HeldPeaks {
    var clip: Clip
    var look: PeakLook?
    var peaks: [PeakTally.Entry]?
    var clears: [Date] = []
    var resolution: Resolution?
    var labels: String?
    var notes: [String] = []
  }

  /// A clip's peaks held over it as a program's recording holds them: the window's hold carried in from its start where
  /// the window's was on, else a hold made over its frames now, its labels read (as `peaks` waits for them).
  private func peaksOver(_ clip: Clip, request: ControlRequest, cancelled: () -> Bool) -> HeldPeaks {
    let settings = peakSettings(for: request)
    let window = Self.holdWindow(request)
    var held: Clip
    var stillReading: Bool
    if clip.hasPeaks {
      held = clip.peaksReplayed(window: window, fresh: false, count: settings.count, rule: settings.rule)
      stillReading = true  // its labels unread then: the window reads them as they come
    } else {
      let hold = PeakHold()
      hold.unit = levelUnit()  // its levels' text in the tinySA's unit, and aside in one that isn't decibels
      hold.window = window
      hold.peakCount = settings.count
      hold.rule = settings.rule
      let moments = MomentBox()
      hold.onChange = { state, time in moments.add(PeakMoment(time: time ?? Date(), state: state)) }
      for frame in clip.frames {
        if let snapshot = frame.snapshot() { hold.add(snapshot, at: max(frame.time, clip.start)) }
      }
      let (state, reading) = hold.labelsRead(by: Date().addingTimeInterval(Self.labelsWait), cancelled: cancelled)
      stillReading = reading
      held = clip.with(peaks: Self.within(clip, moments.all, ending: state))
      guard held.hasPeaks, state != nil else {
        return HeldPeaks(clip: clip, labels: reading ? "reading" : "unreadable", notes: [noGraphNote()])
      }
      if state?.scale != nil {
        held = held.peaksReplayed(window: window, fresh: true, count: settings.count, rule: settings.rule)
      }
    }
    // The clip's latest moment with its labels read: the peaks have their numbers from those moments.
    guard let known = held.peaks.last(where: { $0.scale != nil })?.state,
      let resolution = Self.resolution(of: known)
    else {
      return HeldPeaks(
        clip: held, look: settings.look, labels: stillReading ? "reading" : "unreadable",
        notes: [
          stillReading
            ? "The screen's labels were still being read, so the peaks have no frequencies or levels."
            : "Couldn't read the screen's labels, so the peaks have no frequencies or levels."
        ])
    }
    let tally = PeakTally.tally(of: held)
    return HeldPeaks(
      clip: held, look: settings.look, peaks: tally.entries, clears: tally.clears, resolution: resolution,
      labels: "read")
  }

  /// How finely a hold's screen resolves frequencies and levels, from its labels: a column and a row of its graph.
  static func resolution(of state: PeakHold.State) -> Resolution? {
    guard let scale = state.scale else { return nil }
    return Resolution(
      hertz: (scale.stop - scale.start) / Int64(GraphScale.columns(state.graph)),  // as the firmware spreads the span
      decibels: (abs(scale.perRow) * 100).rounded() / 100)
  }

  /// A hold's moments for a clip, ending with its state once its labels are read: those after the clip's end (the
  /// labels read only after it, the first time a program reads them, say) dated at its end, so the clip keeps them and
  /// knows its frequencies and levels from them.
  static func within(_ clip: Clip, _ moments: [PeakMoment], ending state: PeakHold.State?) -> [PeakMoment] {
    // Ended by another screen's size: what came after was the other screen's, and isn't this clip's.
    if clip.ending != nil {
      let before = moments.filter { $0.time <= clip.end }
      return before + [PeakMoment(time: clip.end, state: before.last?.state)]
    }
    return moments.map { $0.at(min($0.time, clip.end)) } + [PeakMoment(time: clip.end, state: state)]
  }

  /// How long a program's peaks hold each level: until cleared, unless it asks for a period.
  static func holdWindow(_ request: ControlRequest) -> TimeInterval? {
    request.peakHold.flatMap { $0 > 0 ? $0 : nil }
  }

  /// The peaks of a session's recordings (or the one by id) and those it follows cleared now: held afresh from here,
  /// the GIFs clearing there too, the peaks before kept in the recordings' lists. A session's next recording starts
  /// empty too, carrying in none of the window's (the window's own hold is the person's: left as it is).
  private func clearPeaks(_ request: ControlRequest) -> ControlReply {
    let mine = request.session.flatMap(UUID.init(uuidString:))
    if request.id == nil, let mine { _ = sessions.update(mine) { $0.cleared = true } }
    let recordings = lock.locked {
      programRecordings.values.filter { recording in
        recording.hold != nil && recording.session == mine && (request.id.map { recording.id == $0 } ?? (mine != nil))
      }
    }
    let followed = mine.flatMap { id in lock.locked { following[id] } }
    if let id = request.id, recordings.isEmpty { return .failure("No recording with the id \(id) holds peaks.", code: .usage) }
    if request.id == nil, mine.flatMap(sessions.entry) == nil {
      return .failure("Give a recording's id, or clear the peaks in a session.", code: .usage)
    }
    for recording in recordings {
      recording.hold?.reset()
      recording.clearLevels(at: Date(), firstEnded: recording.firstSweep.flatMap(session.sweepEnded))
    }
    followed?.hold.reset()
    var reply = ControlReply(ok: true)
    reply.t = Self.seconds(Date())
    return reply
  }

  /// Speed, frames a second, the shortest playing and the caption checked: nil when they're right.
  static func playingProblem(_ request: ControlRequest) -> ControlReply? {
    if let speed = request.speed, !(1...20).contains(speed) { return .failure("speed: 1 to 20", code: .usage) }
    if let fps = request.fps, !(1...10).contains(fps) { return .failure("fps: 1 to 10, or none for every frame", code: .usage) }
    if let least = request.minPlaying, least < 0 { return .failure("minPlaying: 0 or more seconds", code: .usage) }
    if let hold = request.peakHold, hold < 0 { return .failure("peakHold: seconds, 0 for until cleared", code: .usage) }
    return nil
  }

  /// A recording begun: its frames kept from now on, named in the window; with peaks, its hold started.
  private func begin(_ request: ControlRequest, id: String, output: URL, seconds: TimeInterval?) -> ProgramRecording {
    if request.peaks ?? true { learnScale() }
    let mine = request.session.flatMap(UUID.init(uuidString:))
    let entry = mine.flatMap(sessions.entry)
    let name = entry?.name ?? request.name ?? "another program"
    // Frames want the live screen (the command line's own session is quiet for commands): on while it records.
    acquireLive()
    let settings = peakSettings(for: request)
    let holdsPeaks = (request.peaks ?? true) && session.status.instrument != .nanoVNA
    // The sweep counted before it begins: the one being drawn as it begins is this one or a later one.
    let first = session.sweepsSeen
    // Each sweep's levels a program reads meanwhile, of the sweeps it shows (the one being drawn as it began among
    // them): its peaks from them, exact, when it holds every one's. Heard from before it begins (its start taken once
    // its handler is), so that none comes in between.
    var kept: RecordingLevels?
    var levelsToken: UUID?
    var sweepEndsKept: UUID?
    if holdsPeaks {
      let levels = RecordingLevels(
        first: first, window: Self.holdWindow(request), count: settings.count, rule: settings.rule)
      sweepEndsKept = session.keepSweepEnds(from: first)
      let session = self.session
      levelsToken = session.onLevels { read, done, span, sweep in
        levels.heard(read, done: done, span: span, sweep: sweep, firstEnded: session.sweepEnded(first))
      }
      kept = levels
    }
    let now = Date()
    kept?.begin(at: now, firstEnded: session.sweepEnded(first))
    let frames = session.recorder.begin(at: now, longest: seconds ?? Self.unlimited, uncapped: true)
    let recording = ProgramRecording(
      id: id, frames: frames, began: now, output: output, request: request, session: mine, name: name,
      settings: settings, secondsInMemory: session.recorder.secondsInMemory)
    recording.kept = kept
    recording.levelsToken = levelsToken
    recording.sweepEndsKept = sweepEndsKept
    recording.sweepsAtStart = first
    // The line under the screen: the session's purpose as it changes, or the caption's own words.
    if let caption = request.caption {
      recording.notePurpose(caption == "purpose" ? entry?.purpose : caption, at: recording.began)
    }
    if holdsPeaks {
      let hold = PeakHold()
      hold.unit = levelUnit()  // its levels' text in the tinySA's unit, and aside in one that isn't decibels
      hold.window = Self.holdWindow(request)
      hold.peakCount = recording.settings.count
      hold.rule = recording.settings.rule
      // Begun while the window holds peaks: they're carried in, as the window has them; not after the session
      // cleared its peaks (it starts each recording clean that way), nor when it starts clean.
      if entry?.cleared != true, request.cleanStart != true, let carried = windowPeaks?() {
        hold.seed(carried)
        recording.noteHold(carried, at: now)
      }
      hold.onChange = { [weak recording] state, time in recording?.noteHold(state, at: time ?? Date()) }
      recording.hold = hold
      recording.token = feed(hold, from: recording.began)
    }
    if let mine { _ = sessions.update(mine) { $0.cleared = false } }
    changeRecordings { $0[frames] = name }
    announce?(seconds.map { "Recording \(Int($0)) s for \(name)…" } ?? "Recording for \(name)…")
    return recording
  }

  /// A recording let go without a GIF (its asker went away).
  private func discard(_ recording: ProgramRecording) {
    if let token = recording.token { session.removeFrameHandler(token) }
    if let token = recording.levelsToken { session.removeLevelsHandler(token) }
    if let kept = recording.sweepEndsKept { session.releaseSweepEnds(kept) }
    session.drainFrames()
    _ = session.recorder.end(recording.frames)
    changeRecordings { $0[recording.frames] = nil }
    releaseLive()
  }

  /// A recording stopped: its GIF made (with its peaks held from its start as the window holds them, and its purpose
  /// in the strip when asked) and saved; the reply says what's in it, its peaks among them.
  private func finish(
    _ recording: ProgramRecording, at time: Date = Date(), notes: [String] = [], labelsWait: TimeInterval = labelsWait,
    cancelled: () -> Bool = { false }
  ) -> ControlReply {
    // Levels that come from now on are held only where it shows their sweep (stopped first: letting its frames go can
    // take a while with many waiting). A read on its way of a sweep it shows (its drawing held up a moment) comes in
    // before its levels are taken; one that comes later is too late, its sweep unread.
    recording.stopLevels()
    if let token = recording.token { session.removeFrameHandler(token) }
    if recording.levelsToken != nil { session.waitForReadsInFlight() }
    if let token = recording.levelsToken { session.removeLevelsHandler(token) }
    defer { if let kept = recording.sweepEndsKept { session.releaseSweepEnds(kept) } }
    let sweeps = session.sweepsSeen - recording.sweepsAtStart
    session.drainFrames()  // each frame taken by its end in its clip
    let ended = session.recorder.end(recording.frames, at: time)
    changeRecordings { $0[recording.frames] = nil }
    releaseLive()
    guard var clip = ended else { return .failure("Nothing was recorded. No picture came from the tinySA.", code: .unavailable) }
    clip.notes = recording.notes
    var notes = notes
    // The picture stopping and coming back meanwhile: a `record` request notes it as it goes (its `notes`), the
    // recordings begun with record-start here, from what the session kept.
    if recording.request.command != "record" { notes += session.pictureNotes(from: clip.start, to: clip.end) }
    if let ending = clip.ending { notes.append(ending) }
    let letGo = session.framesLetGo(from: clip.start, to: clip.end)
    if letGo > 0 { notes.append("The Mac fell behind and dropped \(letGo) pictures. The GIF skips them.") }
    Self.log.notice(
      "\(recording.output.lastPathComponent, privacy: .public): \(letGo) frames let go; the frames queue \(self.session.framesQueueDeepest) deep at most so far"
    )
    var look: PeakLook?
    var peaks: [PeakTally.Entry]?
    var clears: [Date] = []
    var labels: String?
    var resolution: Resolution?
    var fromData = false
    var unread: Int?
    if let hold = recording.hold {
      // Its labels read (waited for, as `peaks` waits for them), then its hold made again over the whole clip with
      // them known from the start, as the window's GIFs are: labels on every frame, the hold as fresh as the GIF.
      let (state, stillReading) = hold.labelsRead(by: Date().addingTimeInterval(labelsWait), cancelled: cancelled)
      // Labels its hold read late, the screen having moved on (the first reading by a new process takes most of a
      // minute): known to the replay all the same, so what was held before another layout isn't lost with it.
      var moments = MomentList(seconds: session.recorder.secondsInMemory)
      for moment in Self.within(clip, recording.held, ending: state) {
        guard moment.isOn, moment.scale == nil, var known = moment.state,
          let screen = clip.frame(at: moment.time)?.snapshot(), let scale = hold.knownScale(for: screen)
        else {
          moments.append(moment)
          continue
        }
        known.scale = scale
        moments.append(PeakMoment(time: moment.time, state: known, hidden: moment.hidden))
      }
      let held = clip.with(peaks: moments.all)
      // The clip's latest moment with its labels read: the peaks it lists have their numbers from those moments (a
      // hold cleared at the end, nothing since, still has them).
      var known: PeakHold.State?
      if held.hasPeaks {
        clip =
          state?.scale == nil
          ? held
          : held.peaksReplayed(
            window: Self.holdWindow(recording.request), fresh: false, count: recording.settings.count,
            rule: recording.settings.rule, inMemory: session.recorder.secondsInMemory)
        look = recording.settings.look
        let tally = PeakTally.tally(of: clip)
        clears = tally.clears
        known = clip.peaks.last { $0.scale != nil }?.state
        if let known, let resolved = Self.resolution(of: known) {
          peaks = tally.entries
          resolution = resolved
        }
      }
      // Each sweep it shows (drawn by its end, after its start: the one being drawn as it began among them) read
      // meanwhile by a program (`data 2`, a session reading every sweep), its levels held: its peaks from those, their
      // frequencies and levels exact. The GIF's labels stay the screen's. One sweep it shows without its levels (not
      // read, or read too late), and its peaks are the screen's, saying how many weren't read.
      let shown = session.sweepsShown(endedAfter: clip.start, by: clip.end)
      let unheld = recording.finishLevels(shown: shown) ?? shown
      if let levels = recording.levels, levels.reads >= 2, unheld.isEmpty, let points = levels.points,
        let span = levels.span ?? session.spanRead?.span
          ?? known?.scale.map({ SweepRange(start: $0.start, stop: $0.stop, points: points) })
      {
        let tally = levels.tally(span: span, end: clip.end)
        peaks = tally.entries
        clears = tally.clears
        resolution = LevelPeaks.resolution(of: span, points: points)
        fromData = true
      }
      if let levels = recording.levels, levels.reads > 0 {
        unread = unheld.count
        if !unheld.isEmpty {
          notes.append(
            "\(unheld.count) of the \(shown.count) sweeps in the GIF weren't read with data 2, so its peaks come from "
              + "the screen.")
        }
      }
      let unreadSweeps = unheld.map { sweep in
        "#\(sweep) at \(session.sweepEnded(sweep).map { String(format: "%.3f", $0.timeIntervalSince1970) } ?? "?")"
      }.joined(separator: ", ")
      Self.log.notice(
        "\(recording.output.lastPathComponent, privacy: .public): \(recording.levels?.reads ?? 0) sweeps read, \(sweeps) counted, \(shown.count) shown, \(unheld.count) of them unread\(unreadSweeps.isEmpty ? "" : " (\(unreadSweeps))", privacy: .public): its peaks from \(fromData ? "the reads" : "the screen", privacy: .public)"
      )
      // With the labels never read, no peaks are given: unknown, not none.
      labels = known != nil ? "read" : stillReading ? "reading" : "unreadable"
      if known == nil, !fromData {
        if !held.hasPeaks {
          notes.append(noGraphNote())
        } else {
          notes.append(
            stillReading
              ? "The screen's labels were still being read, so the peaks have no frequencies or levels. Text "
                + "recognition is slow the first time and on a busy Mac, and labels that change every sweep, such as "
                + "zero span's time, can't be read."
              : "Couldn't read the screen's labels, so the peaks have no frequencies or levels.")
        }
      }
    }
    // Faster as asked, but playing at least as long as asked (never slower than it happened).
    var speed = min(max(recording.request.speed ?? 1, 1), 20)
    if let least = recording.request.minPlaying, least > 0, clip.duration / speed < least {
      speed = max(1, clip.duration / least)
    }
    var options = Self.gifOptions(recording.request, speed: speed)
    options.peaks = look
    options.labelsAbove = recording.request.labelOverflow ?? peakSettings().labelsAbove
    let marks = recording.marks.filter { $0.t >= Self.seconds(clip.start) - 0.001 && $0.t <= Self.seconds(clip.end) + 0.001 }
    var reply = save(clip, options: options, for: recording.request, to: recording.output, marks: marks)
    guard reply.ok else { return reply }
    reply.id = recording.request.command == "record" ? nil : recording.id
    if !notes.isEmpty { reply.notes = notes }
    if !marks.isEmpty { reply.marks = marks }
    if let peaks {
      reply.peaks = peaks.map { peak in
        Self.reading(peak, exact: fromData)
      }
      reply.holdSeconds = Self.holdWindow(recording.request) ?? 0
      reply.from = fromData ? "data" : "screen"
      reply.clears = clears.map(Self.seconds)
      reply.resolution = resolution
    }
    reply.unread = unread
    reply.labels = labels
    reply.framesLetGo = letGo
    announce?("Saved \(recording.output.lastPathComponent) for \(recording.name).")
    return reply
  }

  /// How a program's GIF looks and plays: everything the strip can say unless asked not to (the date, the time, how
  /// far in, the bar, the speed), the purpose's line when asked, at `speed`, every frame unless fewer are asked for.
  static func gifOptions(_ request: ControlRequest, speed: Double = 1) -> GIFOptions {
    var options = GIFOptions(
      scale: request.scale == 1 ? 1 : 2, showsDate: request.date ?? true, showsTime: request.time ?? true,
      showsElapsed: request.elapsed ?? true, showsProgress: request.progress ?? true,
      showsSpeed: request.speedIndicator ?? true, speed: speed, framesPerSecond: request.fps)
    options.showsNote = request.caption != nil
    return options
  }

  /// A program's GIF or picture in the theme its request asks for (`ControlRequest.theme(window:)`), worked out as it's
  /// made, its peaks' colours with it: as the app's own light GIFs have them, or the window's.
  func setTheme(_ options: inout GIFOptions, for request: ControlRequest) {
    let settings = peakSettings()
    options.theme = request.theme(window: settings.theme)
    if options.theme == .light, let light = settings.lightLook, var look = options.peaks {
      (look.color, look.labelColor, look.wash) = (light.color, light.labelColor, look.wash == nil ? nil : light.wash)
      options.peaks = look
    }
  }

  private func capture(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    // The seconds kept: the app's window keeps them (a debug check's host too); the command line on its own doesn't.
    guard isApp || session.recorder.keepRecent > 0 else {
      return .failure(
        "\(Edition.name) isn't open, and capture saves the seconds its window keeps. Open the app, or use record.",
        code: .unavailable)
    }
    let output: URL
    switch Self.output(request.output) {
    case .success(let url): output = url
    case .failure(let message): return message
    }
    let recorder = session.recorder
    guard recorder.keepRecent > 0 else {
      return .failure(
        "Instant replay memory is off, so there's nothing to capture. Turn it on in \(Edition.name)'s Settings › Recording.",
        code: .unavailable)
    }
    if let seconds = request.seconds, seconds < 1 { return .failure("Capture at least 1 second.", code: .usage) }
    session.drainFrames()  // up to the latest frame taken
    guard var clip = recorder.recent(request.seconds), clip.duration >= 1 else {
      return .failure("Nothing to capture yet. No picture from the tinySA.", code: .unavailable)
    }
    if let problem = Self.playingProblem(request) { return problem }
    var speed = min(max(request.speed ?? 1, 1), 20)
    if let least = request.minPlaying, least > 0, clip.duration / speed < least { speed = max(1, clip.duration / least) }
    var options = Self.gifOptions(request, speed: speed)
    options.labelsAbove = request.labelOverflow ?? peakSettings().labelsAbove
    var held: HeldPeaks?
    // Trace 1 not live (MIN HOLD, an average, SUBTRACT, FREEZE, off): the window holds no peaks, and none are made
    // over its frames here, which would be the other trace's. The window's own, from before it changed, are kept.
    let notLive = setup.state.traceOneNotLive
    // The tinySA's own markers, as a screenshot goes by them: with Peaks › tinySA Markers, or shown on the latest
    // picture live over USB, the window holds no peaks, and none are made over its frames here (a capture labelled a
    // peak beside marker 1 after LOAD DEFAULTS turned it on, as its screenshot drew none).
    let markers =
      ownMarkersChosen()
      || (session.status.feeder == nil
        && clip.frames.last?.snapshot().map { AnalyzerMarkers.shown(on: $0, menuOpen: ScreenState.of($0) == .menu) }
          == true)
    if request.peaks ?? true, session.status.instrument != .nanoVNA, let notLive, !clip.hasPeaks {
      held = HeldPeaks(clip: clip, notes: [AnalyzerSetup.State.traceOneNote(notLive)])
    } else if request.peaks ?? true, session.status.instrument != .nanoVNA, markers, !clip.hasPeaks {
      held = HeldPeaks(clip: clip, notes: ["The tinySA's own markers are on, so the GIF has no peaks."])
    } else if request.peaks ?? true, session.status.instrument != .nanoVNA {
      let over = peaksOver(clip, request: request, cancelled: cancelled)
      clip = over.clip
      options.peaks = over.look
      held = over
      if let notLive { held?.notes.append(AnalyzerSetup.State.traceOneNote(notLive)) }
    }
    var reply = save(clip, options: options, for: request, to: output)
    // Its peaks as a recording's reply gives them: none while the labels are unread (unknown, not none).
    if reply.ok, let held {
      if let peaks = held.peaks {
        reply.peaks = peaks.map { Self.reading($0) }
        reply.holdSeconds = Self.holdWindow(request) ?? 0
        reply.from = "screen"
        reply.clears = held.clears.map(Self.seconds)
        reply.resolution = held.resolution
      }
      reply.labels = held.labels
      if !held.notes.isEmpty { reply.notes = held.notes }
    }
    if reply.ok {
      // The picture stopping and coming back over the seconds it saves, as a recording's notes say it.
      let stops = session.pictureNotes(from: clip.start, to: clip.end)
      if !stops.isEmpty { reply.notes = (reply.notes ?? []) + stops }
      if let seconds = request.seconds, seconds > clip.duration + 0.5 {
        reply.notes = (reply.notes ?? []) + ["Only \(Int(clip.duration)) seconds were kept."]
      }
      let letGo = session.framesLetGo(from: clip.start, to: clip.end)
      reply.framesLetGo = letGo
      if letGo > 0 { reply.notes = (reply.notes ?? []) + ["The Mac fell behind and dropped \(letGo) pictures. The GIF skips them."] }
      announce?("Saved \(output.lastPathComponent) for \(request.name ?? "another program").")
    }
    return reply
  }

  private func screenshot(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    switch screenshotPicture(request, cancelled: cancelled) {
    case .failure(let reply): return reply
    case .success(let shot): return screenshotFile(shot, cancelled: cancelled)
    }
  }

  /// A screenshot's picture, taken as the commands before it left the screen, with what its peaks are drawn from: all
  /// its file needs, whether made at once or beside the console work (`start`).
  struct Shot: Sendable {
    var request: ControlRequest
    var output: URL
    var snapshot: Snapshot
    var time: Date
    var source: String
    var span: SweepRange?
    var look: PeakLook?
    /// The peaks' state as the picture was taken, and the hold it came from (whose labels may still be being read) with
    /// its count.
    var held: PeakHold.State?
    var hold: PeakHold?
    var count = 5
    var rule = PeakRule.standard

    /// Whether its peaks wait for the screen's labels.
    var waits: Bool { hold != nil && held != nil && held?.scale == nil }
  }

  /// The screen as it is after everything sent before (over USB, a capture now; from a feeder, its latest picture),
  /// and its peaks as they're held then: those of the program's own recording with peaks (its session's latest, else
  /// any's), else the window's hold while it's on, else the screen's own peaks now. Uses the console (a capture, the
  /// scale learned): in order.
  func screenshotPicture(_ request: ControlRequest, cancelled: () -> Bool) -> Result<Shot, ControlReply> {
    let output: URL
    switch Self.output(request.output) {
    case .success(let url): output = url
    case .failure(let message): return .failure(message)
    }
    if let failure = waitForPicture(cancelled: cancelled) {
      var reply = failure
      reply.code = ControlReply.Code.unavailable.rawValue
      return .failure(reply)
    }
    let snapshot: Snapshot
    let time: Date
    switch session.screenNow() {
    case .some(.success(let now)):
      snapshot = now
      time = Date()
    case .some(.failure(let error)):
      return .failure(.failure(error.description, code: Self.code(error)))
    case .none:
      session.drainFrames()  // a feeder's latest picture stored
      guard let (latest, at) = session.recorder.latestSnapshot() else {
        return .failure(.failure("No picture yet.", code: .unavailable))
      }
      snapshot = latest
      time = at
    }
    var shot = Shot(
      request: request, output: output, snapshot: snapshot, time: time, source: session.status.source,
      span: session.spanRead?.span)
    // With Peaks › tinySA Markers the tinySA's markers are the peaks, as the window shows them: none drawn over them,
    // and no hold of the screen's own made for it (a screenshot labelled a peak beside the markers).
    guard request.peaks ?? true, session.status.instrument != .nanoVNA, !ownMarkersChosen() else {
      return .success(shot)
    }
    learnScale()
    let settings = peakSettings(for: request)
    shot.look = settings.look
    shot.count = settings.count
    shot.rule = settings.rule
    let mine = request.session.flatMap(UUID.init(uuidString:))
    session.drainFrames()  // the holds as of the frames taken up to the picture
    let holds = lock.locked { programRecordings.values.filter { $0.hold != nil }.sorted { $0.began < $1.began } }
    if let hold = (holds.last { $0.session == mine && mine != nil } ?? holds.last)?.hold {
      shot.hold = hold
      shot.held = hold.state
      shot.count = hold.peakCount
      shot.rule = hold.rule
    } else if let state = windowPeaks?() {
      shot.held = state
      shot.rule = peakSettings().rule
    } else {
      let hold = PeakHold()
      hold.unit = levelUnit()  // its levels' text in the tinySA's unit, and aside in one that isn't decibels
      hold.window = settings.window
      hold.peakCount = settings.count
      hold.rule = settings.rule
      hold.add(snapshot, at: time)
      shot.hold = hold
      shot.held = hold.state
    }
    // A rule of the request's own: the held tops picked again by it, their numbers kept.
    if request.minHeight != nil || request.relativeHeight != nil, shot.rule != settings.rule, let held = shot.held {
      shot.held = PeakHold.picked(held, count: shot.count, rule: settings.rule)
      shot.rule = settings.rule
    }
    // The tinySA's own markers on the picture, live over USB and not the Peaks menu's choice: no peaks drawn over them,
    // as the window holds its peaks back while they show (a screenshot labelled a peak beside four of them). A feeding
    // program's pictures keep their peaks, its markers its own.
    if session.status.feeder == nil, !ownMarkersChosen(),
      AnalyzerMarkers.shown(on: snapshot, menuOpen: ScreenState.of(snapshot) == .menu)
    {
      shot.held = nil
      shot.hold = nil
    }
    return .success(shot)
  }

  /// The peaks a screenshot draws: those held as its picture was taken, never the hold's later ones (the session's work
  /// goes on meanwhile: its peaks cleared, another span). When their labels weren't read then, the picture's own labels
  /// are waited for (as the hold reads them, or read here once its read is of others) and put to those peaks; labels
  /// that can't be read leave them without their numbers.
  func screenshotPeaks(_ shot: Shot, cancelled: () -> Bool) -> PeakHold.State? {
    guard shot.waits, let hold = shot.hold, let held = shot.held else { return shot.held }
    let (_, stillReading) = hold.labelsRead(by: Date().addingTimeInterval(Self.labelsWait), cancelled: cancelled)
    var scale = hold.knownScale(for: shot.snapshot)
    if scale == nil, !stillReading, !cancelled(), let graph = Graph.find(on: shot.snapshot) {
      scale = GraphScale.read(graph, on: shot.snapshot)  // the hold read other labels since (another span)
    }
    guard let scale else { return held }
    let labelled = PeakHold(readsLabels: false)
    labelled.unit = held.unit.map(LevelUnit.init)  // its levels in the tinySA's unit, as held
    labelled.window = held.window
    labelled.peakCount = shot.count
    labelled.rule = shot.rule
    labelled.seed(held)
    labelled.add(shot.snapshot, at: shot.time, labels: scale)
    return labelled.state?.scale == nil ? held : labelled.state
  }

  /// A screenshot's file, its peaks drawn (`screenshotPeaks`).
  private func screenshotFile(_ shot: Shot, cancelled: () -> Bool) -> ControlReply {
    let held = screenshotPeaks(shot, cancelled: cancelled)
    let scale = shot.request.scale == 2 ? 2 : 1
    var options = GIFOptions(scale: scale, showsDate: false, showsTime: false)
    options.peaks = shot.look
    options.labelsAbove = shot.request.labelOverflow ?? peakSettings().labelsAbove
    setTheme(&options, for: shot.request)
    let picture =
      scale == 1 && held == nil && options.theme == .dark
      ? shot.snapshot
      : GIF.stillWithRoom(shot.snapshot, caption: Caption(clock: shot.time), options: options, peaks: held)
    guard let png = picture.png() else { return .failure("Couldn't make the picture.") }
    do {
      try png.write(to: shot.output, options: .atomic)
    } catch {
      return .failure("Couldn't write \(shot.output.path). \(error.localizedDescription)")
    }
    var reply = ControlReply(ok: true)
    reply.file = shot.output.path
    reply.bytes = png.count
    reply.width = picture.width
    reply.height = picture.height
    reply.theme = options.theme.rawValue
    reply.start = Self.iso(shot.time)
    reply.t0 = Self.seconds(shot.time)  // when the picture was the screen
    reply.t1 = Self.seconds(shot.time)
    reply.source = shot.source
    // The span it shows: as the analyzer said it last, else as its labels read.
    reply.sweep = shot.span ?? held?.scale.map { SweepRange(start: $0.start, stop: $0.stop) }
    return reply
  }

  #if !STORE_EDITION
    /// What's left of a session's request begun in order (`start`): its reply now, or the rest to carry out beside the
    /// console work, its reply when that's done.
    public enum Begun: Sendable {
      case done(ControlReply)
      case beside(@Sendable () -> ControlReply)
    }

    /// A session's request asked with a ref that's begun in order and may finish beside the console work: a screenshot.
    /// Its picture is taken now, in order, as the commands before it left the screen; a wait for the screen's labels,
    /// and its file, are left to run beside, so the commands after it don't wait for them. Nil for any other request
    /// (carried out whole, `handle`). `cancelled`: as `handle`'s, asked later too.
    public func start(_ request: ControlRequest, cancelled: @escaping @Sendable () -> Bool) -> Begun? {
      guard request.command == "screenshot" else { return nil }
      var reply: ControlReply
      if let problem = request.validate() {
        reply = problem
      } else if let mine = request.session.flatMap(UUID.init(uuidString:)),
        sessions.entry(mine).map({ $0.closing != nil }) ?? !lock.locked({ localSessions.contains(mine) })
      {
        reply = .failure("The session has ended.", code: .cancelled)
      } else {
        switch screenshotPicture(request, cancelled: cancelled) {
        case .failure(let failure): reply = failure
        case .success(let shot) where shot.waits:
          return .beside { [self] in
            var reply = screenshotFile(shot, cancelled: cancelled)
            reply.ref = reply.ref ?? request.ref
            return reply
          }
        case .success(let shot): reply = screenshotFile(shot, cancelled: cancelled)
        }
      }
      if reply.ref == nil { reply.ref = request.ref }
      return .done(reply)
    }
  #endif

  /// The span the analyzer sweeps, or with start and stop, sets it: the span now and, after a change, before.
  private func sweep(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    let target: SweepRange?
    switch Self.span(request) {
    case .success(let span): target = span
    case .failure(let message): return message
    }
    if let failure = waitForPicture(cancelled: cancelled) { return failure }
    var lease: UUID?
    if target != nil {
      switch takeSpan() {
      case .success(let token): lease = token
      case .failure(let message): return message
      }
    }
    defer { giveBackSpan(lease) }
    // Only asked what the span is while a program feeds the pictures: its screen's labels say it, without borrowing
    // the analyzer from the program (a borrow if they can't be read).
    if target == nil, session.status.feeder != nil, let span = Self.spanOnScreen(session.recorder.latestSnapshot()) {
      var reply = ControlReply(ok: true)
      reply.source = session.status.source
      reply.sweep = span
      return reply
    }
    switch session.sweep(target) {
    case .failure(let error): return .failure(error.description, code: Self.code(error))
    case .success(let change):
      var reply = ControlReply(ok: true)
      reply.source = session.status.source
      reply.shift = setup.state.frequencyShift
      if target != nil {
        reply.sweep = change.after
        reply.previousSweep = change.before
        announce?("\(request.name ?? "Another program") set the span to \(change.after.label).")
      } else {
        reply.sweep = change.before
      }
      return reply
    }
  }

  /// The highest peaks of the live trace over some seconds (10 by default), held from the screen as the app's peak hold
  /// does: without asking the analyzer anything, so it works on fed pictures too. Only those at or above `above` and
  /// from `start` to `stop` when given; with `output`, a picture of the screen labelled with them (`finish`).
  private func peaks(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    let seconds = request.seconds ?? 10
    guard seconds >= 1, seconds <= 600 else { return .failure("seconds: 1 to 600", code: .usage) }
    // The picture's path checked before the seconds go by.
    let picture: URL?
    if request.output == nil {
      picture = nil
    } else {
      switch Self.output(request.output) {
      case .success(let url): picture = url
      case .failure(let message): return message
      }
    }
    if let failure = waitForPicture(cancelled: cancelled) { return failure }
    guard session.status.instrument != .nanoVNA else { return .failure("Peaks work only with a tinySA.", code: .unsupported) }
    let asked = Date()
    // The labels' scale learned first, for the screen's peaks (`sweep` and `trace` asked), unless a program reads every
    // sweep's levels now: those give the peaks, and asking the analyzer meanwhile would take sweeps from its reads.
    if !session.levelsReadEverySweep { learnScale() }
    let hold = PeakHold()
    hold.unit = levelUnit()  // its levels' text in the tinySA's unit, and aside in one that isn't decibels
    hold.peakCount = min(max(request.count ?? 5, 1), PeakHold.mostPeaks)
    hold.rule = peakSettings(for: request).rule
    // The screen as it is now first (a slow sweep may not finish within the seconds asked), then every frame; and the
    // levels programs read meanwhile (`data 2`): when every sweep is read, the peaks come from those, exact.
    // How long each peak's signal was seen, as the side list measures it.
    let seen = SeenPeaks()
    hold.onChange = { state, _ in seen.update(state) }
    let token = feed(hold)
    let levels = LevelsWatch(count: hold.peakCount, rule: hold.rule)
    let sweepsAtStart = session.sweepsSeen
    // Each sweep's end over its seconds kept, however many come, to count them all.
    let sweepEndsKept = session.keepSweepEnds(from: sweepsAtStart)
    defer { session.releaseSweepEnds(sweepEndsKept) }
    let bottom = ScreenBottom(session)
    let levelsToken = session.onLevels { read, done, span, _ in
      levels.add(read, at: done, span: span, bottomLevel: bottom.current())
    }
    let began = Date()
    let end = began.addingTimeInterval(seconds)
    while Date() < end {
      if cancelled() {
        session.removeFrameHandler(token)
        session.removeLevelsHandler(levelsToken)
        return .failure("Cancelled", code: .cancelled)
      }
      Thread.sleep(forTimeInterval: min(0.1, max(0, end.timeIntervalSinceNow)))
    }
    session.removeFrameHandler(token)
    session.waitForReadsInFlight()  // a read on its way of a sweep drawn over the seconds: its levels too
    session.removeLevelsHandler(levelsToken)
    let read = levels.current
    let sweeps = session.sweepsSeen - sweepsAtStart
    // Each sweep drawn over its seconds read by a program: the peaks from those.
    let shown = session.sweeps(endedAfter: began, by: Date())
    let everySweep = read.reads >= 2 && shown.unread == 0
    Self.log.notice(
      "peaks over \(seconds, privacy: .public) s (\(Date().timeIntervalSince(asked), privacy: .public) s in all): \(read.reads, privacy: .public) reads, \(sweeps, privacy: .public) sweeps counted, \(shown.seen) drawn, \(shown.unread) of them unread: from the \(everySweep ? "reads" : "screen", privacy: .public)"
    )
    if everySweep, let points = read.points {
      // The span the reads were of, or asked now (`sweep`), the seconds over, unless a program reads every sweep (the
      // span then comes from the screen's labels, below: asking would take a sweep from its reads).
      var span = read.span ?? session.spanRead?.span
      if span == nil, !session.levelsReadEverySweep, case .success(let run) = session.console(["sweep"]),
        run.stopped == nil, let reply = run.sent.first?.reply
      {
        span = SweepRange(reply: reply)
      }
      if let span, span.points.map({ $0 == points }) ?? true {
        var reply = Self.peaks(from: read, span: span, points: points, count: hold.peakCount, seconds: seconds,
          source: session.status.source)
        reply.unread = 0
        // A picture's peaks are the screen's, held over the same seconds: their labels read first.
        let held = picture == nil ? nil : hold.labelsRead(by: Date().addingTimeInterval(Self.labelsWait), cancelled: cancelled).state
        return finish(reply, picture: picture, held: held, request: request)
      }
    }
    // The labels are read in the background as the frames come: a read still under way is waited for (the first one
    // after a macOS update takes most of a minute, and one given up would leave the next run to start it over), and
    // labels still unread are read once more from the latest frame.
    let watched = Date()
    let (held, stillReading) = hold.labelsRead(by: watched.addingTimeInterval(Self.labelsWait), cancelled: cancelled)
    if cancelled() { return .failure("Cancelled", code: .cancelled) }
    guard let state = held else { return .failure(noGraphNote(), code: .unavailable) }
    var reply = ControlReply(ok: true)
    reply.source = session.status.source
    reply.seconds = seconds
    guard let scale = state.scale else {
      reply.notes = [
        stillReading
          ? "The screen's labels kept changing as they were read, so frequencies and levels are unknown. Labels that "
            + "change every sweep, such as zero span's time, can't be read."
          : "Couldn't read the screen's labels, so frequencies and levels are unknown. A menu may be covering them."
      ]
      reply.labels = stillReading ? "reading" : "unreadable"  // no peaks given: unknown, not none
      return finish(reply, picture: picture, held: state, request: request)
    }
    // Every sweep read, the span from the screen's labels (none read back): the peaks from the reads all the same.
    if everySweep, let points = read.points {
      var fromData = Self.peaks(
        from: read, span: SweepRange(start: scale.start, stop: scale.stop, points: points), points: points,
        count: hold.peakCount, seconds: seconds, source: session.status.source)
      fromData.labels = "read"
      fromData.unread = 0
      return finish(fromData, picture: picture, held: state, request: request)
    }
    reply.labels = "read"
    reply.from = "screen"
    if read.reads > 0 {
      reply.unread = shown.unread
      if shown.unread > 0 {
        reply.notes = (reply.notes ?? [])
          + ["\(shown.unread) of the \(shown.seen) sweeps weren't read with data 2, so the peaks come from the screen."]
      }
    }
    let late = Date().timeIntervalSince(watched)
    if late >= 5 {
      reply.notes =
        (reply.notes ?? []) + [
          "The screen's labels took \(Int(late.rounded())) s longer to read. The Mac's text recognition takes longer "
            + "the first time, such as after a macOS update."
        ]
    }
    reply.sweep = SweepRange(start: scale.start, stop: scale.stop)
    reply.resolution = Self.resolution(of: state)
    reply.peaks = state.peaks.compactMap { peak in
      guard let frequency = peak.frequency, let level = peak.level else { return nil }
      var reading = PeakReading(frequency: frequency, level: (level * 10).rounded() / 10)
      reading.byHand = peak.byHand ? true : nil
      seen.fill(&reading, for: peak, in: state.graph)
      return reading
    }
    return finish(reply, picture: picture, held: state, request: request)
  }

  /// A `peaks` reply as it goes: only the peaks its request wants (`wanted`: at or above `above`, from `start` to
  /// `stop`), and with a picture asked for, the screen now with the request's own hold (`held`, over its seconds) and
  /// exactly the reply's peaks labelled (`picturePeaks`). Never the window's hold or a recording's, which go back
  /// further than the request.
  private func finish(_ reply: ControlReply, picture: URL?, held: PeakHold.State?, request: ControlRequest) -> ControlReply {
    var reply = reply
    reply.peaks = reply.peaks.map { Self.wanted($0, by: request) }
    if let warnings = inputWarnings?() {
      reply.inputWarning = warnings.worst?.name
      reply.peaks = reply.peaks?.map { peak in
        var peak = peak
        peak.inputWarning = warnings.signals.filter { abs($0.frequency - peak.frequency) <= $0.near }
          .map(\.warning).max()?.name
        return peak
      }
    }
    guard let picture else { return reply }
    guard let (snapshot, time) = session.recorder.latestSnapshot() else {
      reply.notes = (reply.notes ?? []) + ["No picture of the screen to label."]
      return reply
    }
    var options = GIFOptions(scale: request.scale == 2 ? 2 : 1, showsDate: false, showsTime: false)  // as a screenshot's
    options.peaks = peakSettings().look
    options.labelsAbove = request.labelOverflow ?? peakSettings().labelsAbove
    setTheme(&options, for: request)
    let labelled = held.map { Self.picturePeaks($0, for: reply.peaks ?? []) }
    let still = GIF.stillWithRoom(snapshot, caption: Caption(clock: time), options: options, peaks: labelled)
    guard let png = still.png() else {
      reply.notes = (reply.notes ?? []) + ["Couldn't make the picture."]
      return reply
    }
    do {
      try png.write(to: picture, options: .atomic)
    } catch {
      reply.notes = (reply.notes ?? []) + ["Couldn't write \(picture.path). \(error.localizedDescription)"]
      return reply
    }
    reply.file = picture.path
    reply.bytes = png.count
    reply.width = still.width
    reply.height = still.height
    reply.theme = options.theme.rawValue
    return reply
  }

  /// The peaks a `peaks` request wants, of those found: at or above its level (`above`) and from its `start` to its
  /// `stop`. The reply lists these and the picture labels these, so the two never differ.
  static func wanted(_ peaks: [PeakReading], by request: ControlRequest) -> [PeakReading] {
    peaks.filter { peak in
      if let above = request.above, peak.level < above { return false }
      if let start = request.start, let stop = request.stop, peak.frequency < start || peak.frequency > stop {
        return false
      }
      return true
    }
  }

  /// The peaks a `peaks` picture labels: exactly those its reply gives, with the reply's numbers, from the measured
  /// levels or the screen alike, so the picture never shows a peak the reply doesn't. Each goes on the hold's line at
  /// its frequency, at the line's highest point within two columns, where the screen draws the peak. Without the
  /// screen's labels read there's nowhere to put them: the line alone.
  static func picturePeaks(_ state: PeakHold.State, for returned: [PeakReading]) -> PeakHold.State {
    var state = state
    let graph = state.graph
    guard let scale = state.scale, scale.stop > scale.start, graph.right - graph.left > 1 else {
      state.peaks = []
      return state
    }
    let columns = GraphScale.columns(graph)  // as the firmware spreads the span (`GraphScale.frequency(column:of:)`)
    state.peaks = returned.enumerated().compactMap { rank, reading in
      let across = Double(reading.frequency - scale.start) / Double(scale.stop - scale.start) * columns
      let center = graph.left + Int(across.rounded())
      guard center >= graph.left, center < graph.right else { return nil }
      var top: (column: Int, row: Int)?
      for column in max(graph.left, center - 2)...min(graph.right - 1, center + 2) {
        let i = column - graph.left
        guard i < state.rows.count, let row = state.rows[i] else { continue }
        if let found = top, found.row <= row { continue }
        top = (column, row)
      }
      let column = top?.column ?? center
      let level = Int(((reading.level - scale.level0) / scale.perRow).rounded())
      let row = top?.row ?? min(max(level, graph.top), graph.bottom)
      let i = column - graph.left
      var peak = PeakHold.Peak(column: column, row: row, time: i < state.times.count ? state.times[i] : nil)
      peak.number = rank + 1
      peak.frequency = reading.frequency
      peak.level = reading.level
      return peak
    }
    return state
  }

  /// A `peaks` reply from the levels programs read over its seconds, every sweep: the peaks held at the end, highest
  /// first, their frequencies the span's points, their levels to a hundredth of a dB.
  static func peaks(
    from read: LevelPeaks, span: SweepRange, points: Int, count: Int, seconds: TimeInterval, source: String
  ) -> ControlReply {
    var reply = ControlReply(ok: true)
    reply.source = source
    reply.seconds = seconds
    reply.from = "data"
    reply.sweep = SweepRange(start: span.start, stop: span.stop, points: points)
    reply.resolution = LevelPeaks.resolution(of: span, points: points)
    let held = read.tally(span: span, end: Date()).entries.filter(\.held).sorted { $0.level > $1.level }.prefix(count)
    reply.peaks = held.map { PeakReading(frequency: $0.frequency, level: ($0.level * 100).rounded() / 100) }
    return reply
  }

  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "live console")

  /// The screen's bottom line in dBm, from its reference level and scale, for the cap on the floor of peaks found from
  /// levels once it has risen (`LevelHold.bottomLevel`), as on the screen (`PeakHold.noiseRow`). Read off the latest
  /// picture in the background, again every 10 s, as the reference level may change; nil till a reading, and the floor
  /// is then the held levels' median, which the log says once.
  final class ScreenBottom: @unchecked Sendable {
    private let session: Session
    private let lock = NSLock()
    private var value: Double?
    private var readAt: Date?
    private var reading = false
    private var saidUnread = false

    init(_ session: Session) { self.session = session }

    func current() -> Double? {
      let start: Bool = lock.locked {
        guard !reading, readAt.map({ Date().timeIntervalSince($0) >= 10 }) ?? true else { return false }
        reading = true
        return true
      }
      if start {
        let latest = session.recorder.latestSnapshot()
        Thread { [self] in
          let bottom = Self.bottom(of: latest)
          lock.locked {
            if let bottom { value = bottom }
            readAt = Date()
            reading = false
          }
        }.start()
      }
      return lock.locked {
        if value == nil, readAt != nil, !saidUnread {
          saidUnread = true
          Automation.log.notice("peaks from levels: the screen's levels unread, the floor is the held levels' median")
        }
        return value
      }
    }

    static func bottom(of latest: (snapshot: Snapshot, time: Date)?) -> Double? {
      guard let latest, let graph = Graph.find(on: latest.snapshot), let scale = GraphScale.read(graph, on: latest.snapshot)
      else { return nil }
      return scale.level(atRow: Double(graph.bottom))
    }
  }
  /// When the window shows the picture of a screen a program's command put up.
  private static let pictureLog = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "window")

  /// The levels programs read while a request watches (`peaks`), for its peaks from them.
  private final class LevelsWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var peaks: LevelPeaks

    init(count: Int, rule: PeakRule) {
      peaks = LevelPeaks(window: nil, count: count, rule: rule)
    }

    func add(_ levels: [Double], at time: Date, span: SweepRange?, bottomLevel: Double?) {
      lock.locked { peaks.add(levels, at: time, span: span, bottomLevel: bottomLevel) }
    }

    var current: LevelPeaks { lock.locked { peaks } }
  }

  private func status() -> ControlReply {
    let status = session.status
    var reply = ControlReply(ok: true)
    reply.app = isApp
    reply.version = version
    reply.build = build  // which build answers, for a program to tell
    reply.`protocol` = ControlReply.protocolVersion
    let instruments = DeviceFinder.instruments()
    reply.devices = instruments.map { "\($0.product) at \($0.path)" }
    reply.analyzers = instruments.map { AnalyzerOnUSB(product: $0.product, path: $0.path) }
    // Who has it, and what's known of it: never asked of the analyzer for this.
    if let analyzer = session.analyzer {
      reply.analyzer = AnalyzerStatus(
        model: analyzer.model, firmware: analyzer.firmware, port: analyzer.port, paused: session.paused,
        armed: setup.state.panel?.armed, traceOne: setup.state.traceOneNotLive)
    }
    if let read = session.spanRead {
      reply.span = SpanStatus(
        start: read.span.start, stop: read.span.stop, points: read.span.points, from: "sweep", t: Self.seconds(read.at),
        shift: setup.state.frequencyShift)
    } else if let latest = session.recorder.latestSnapshot(), let held = windowPeaks?(), let scale = held.scale {
      reply.span = SpanStatus(start: scale.start, stop: scale.stop, points: nil, from: "labels", t: Self.seconds(latest.time))
    }
    let all = sessions.all
    reply.sessions = all.map(\.holder)
    reply.holder = sessions.holder?.holder
    reply.waiting = sessions.waiting.map { waiter in
      let why: String
      switch waiter.why {
      case .person: why = "person"
      case .recording: why = "recording"
      case .holder: why = "holder"
      }
      return WaitingStatus(name: waiter.name, for: why)
    }
    reply.personKeeps = sessions.keptByPerson
    reply.personRecording = sessions.personRecordingSince != nil
    if let held = windowPeaks?() { reply.labels = held.scale == nil ? "reading" : "read" }
    #if !STORE_EDITION
      if let feed = FeedState.current() { reply.feeder = "\(feed.name ?? "a program") (\(feed.state))" }
      if let borrow = BorrowRequest.current() { reply.borrower = "\(borrow.name) (process \(borrow.pid))" }
    #endif
    guard isApp else { return reply }
    reply.source = status.source
    reply.picture = status.note == nil
    reply.usb = status.controllable
    reply.note = status.note
    reply.keptSeconds = session.recorder.keepRecent
    reply.availableSeconds = (session.recorder.recentSeconds() * 10).rounded() / 10
    reply.recordings = session.recorder.recordingCount
    reply.editing = editing
    if let hold = referenceHold?() {
      reply.referenceHeld = hold.level
      reply.referenceAutoAt = hold.autoAt.map(Self.seconds)
    }
    if let known = readings?() {
      reply.rbw = known.rbw
      reply.sweepTime = known.sweepTime
      reply.externalGain = known.externalGain
    }
    reply.inputWarning = inputWarnings?().worst?.name
    reply.attenuationHeld = attenuationHold?()
    return reply
  }

  // MARK: Helpers

  /// The span a screen's labels say ("START 902.000000MHz … STOP 928.000000MHz"), or nil when they can't be read.
  /// The span on the screen now (its labels read): for analyzer.back, which waits for it however long the read takes
  /// (the first by a new process, minutes on a busy Mac), so the event comes late with its span rather than without
  /// it (up to 1.7, given up after 1.5 s). Nil when it can't be read, or once `stop` says the wait is over (the
  /// session ending).
  public func spanOnScreenNow(stop: () -> Bool = { false }) -> SweepRange? {
    guard let latest = session.recorder.latestSnapshot() else { return nil }
    let read = SpanRead()
    Thread { read.finish(Self.spanOnScreen(latest)) }.start()
    while true {
      if let done = read.wait(until: Date().addingTimeInterval(0.1)) { return done }
      if stop() { return nil }
    }
  }

  public static func spanOnScreen(_ latest: (snapshot: Snapshot, time: Date)?) -> SweepRange? {
    guard let latest, let graph = Graph.find(on: latest.snapshot), let scale = GraphScale.read(graph, on: latest.snapshot)
    else { return nil }
    return SweepRange(start: scale.start, stop: scale.stop)
  }

  /// The span for this request alone, while it lasts; refused when another holds it, or when the analyzer's span
  /// can't be set from here (a NanoVNA, the original tinySA, a feeding program that can't lend it now). With a feeding
  /// program that lends it, the session borrows the analyzer for each change.
  private func takeSpan() -> Result<UUID, ControlReply> {
    let status = session.status
    guard status.settable else {
      let why =
        status.feeder.map { feeder in
          !status.lends
            ? "\(feeder) is using the tinySA and doesn't lend it. Set the span in that program."
            : status.note.map { "\(feeder) can't lend the tinySA now. \($0)" } ?? "This works only on a tinySA Ultra."
        } ?? "This works only on a tinySA Ultra connected to this Mac."
      return .failure(.failure("Couldn't set the span. \(why)", code: why.contains("only on") ? .unsupported : .unavailable))
    }
    return lock.locked {
      guard spanHolder == nil else {
        return .failure(
          .failure("Another request set the span for its recording. Try again when that recording ends.", code: .busy))
      }
      let token = UUID()
      spanHolder = token
      return .success(token)
    }
  }

  private func giveBackSpan(_ token: UUID?) {
    guard let token else { return }
    lock.locked { if spanHolder == token { spanHolder = nil } }
  }

  /// The span a request asks for: nil without one; both ends, in order, or a failure.
  static func span(_ request: ControlRequest) -> Result<SweepRange?, ControlReply> {
    switch (request.start, request.stop) {
    case (nil, nil): return .success(nil)
    case let (start?, stop?) where start >= 0 && start < stop: return .success(SweepRange(start: start, stop: stop))
    case (_?, _?): return .failure(.failure("The span's start must be below its stop.", code: .usage))
    default: return .failure(.failure("A span needs both a start and a stop.", code: .usage))
    }
  }

  /// Waits until `count` new frames have come since `moment` (a sweep drawn after a change), at most 15 seconds.
  private func waitForFrames(after moment: Date, count: Int, cancelled: () -> Bool) {
    var seen: Set<Date> = []
    let deadline = Date().addingTimeInterval(15)
    while seen.count < count, Date() < deadline, !cancelled() {
      if let time = session.recorder.latestSnapshot()?.time, time > moment { seen.insert(time) }
      Thread.sleep(forTimeInterval: 0.05)
    }
  }

  /// Waits for a live picture: nil when there is one, else why there isn't.
  private func waitForPicture(cancelled: () -> Bool) -> ControlReply? {
    let deadline = Date().addingTimeInterval(pictureWait)
    while true {
      if session.status.note == nil, session.recorder.hasSnapshot { return nil }
      if cancelled() { return .failure("Cancelled", code: .cancelled) }
      if Date() > deadline {
        return .failure("No picture from the tinySA. \(session.status.note ?? "Nothing has come from it yet.")", code: .unavailable)
      }
      Thread.sleep(forTimeInterval: 0.1)
    }
  }

  /// A program's GIF made and written, in the theme its request asks for: every one goes through here.
  private func save(
    _ clip: Clip, options: GIFOptions, for request: ControlRequest, to output: URL, marks: [Mark] = []
  ) -> ControlReply {
    var options = options
    setTheme(&options, for: request)
    let source = session.status.source
    // The program's marks after the rest, each with its moment: "at 18:04:12.250: antenna 2 on".
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "en_US_POSIX")
    clock.dateFormat = "HH:mm:ss.SSS"
    let marked = marks.map { "at \(clock.string(from: Date(timeIntervalSince1970: $0.t))): \($0.text)" }
    options.comment = ([source.isEmpty ? nil : source, "\(Self.iso(clip.start)) to \(Self.iso(clip.end))", "\(Edition.name) \(version)"] + marked)
      .compactMap { $0 }.joined(separator: " · ")
    // Written as it's made, an image at a time: an hours-long recording's GIF is never all in memory.
    let gif: GIFResult
    do {
      guard let made = try GIF.write(clip, options: options, to: output) else {
        return .failure("Couldn't make the GIF.")
      }
      gif = made
    } catch {
      return .failure("Couldn't write \(output.path). \(error.localizedDescription)")
    }
    var reply = ControlReply(ok: true)
    reply.file = output.path
    reply.bytes = gif.bytes
    reply.width = gif.width
    reply.height = gif.height
    reply.theme = options.theme.rawValue
    // How long it recorded, and how long it plays, at what speed.
    reply.seconds = (clip.duration * 100).rounded() / 100
    reply.playing = (gif.duration * 100).rounded() / 100
    reply.speed = (options.playingSpeed * 100).rounded() / 100
    reply.frames = clip.frames.count
    reply.images = gif.images
    reply.start = Self.iso(clip.start)
    reply.end = Self.iso(clip.end)
    // The same moments as every other reply's times: seconds since 1970, to the ms.
    reply.t0 = Self.seconds(clip.start)
    reply.t1 = Self.seconds(clip.end)
    reply.source = source
    return reply
  }

  private func changeRecordings(_ change: (inout [UUID: String]) -> Void) {
    let names = lock.locked { () -> [String] in
      change(&recordingNames)
      return recordingNames.values.sorted()
    }
    onRecordingsChange?(names)
  }

  /// The output path: absolute, in a folder that exists, not a folder itself.
  static func output(_ path: String?) -> Result<URL, ControlReply> {
    guard let path, !path.isEmpty else { return .failure(.failure("Give an output path to save to.", code: .usage)) }
    let expanded = (path as NSString).expandingTildeInPath
    guard expanded.hasPrefix("/") else {
      return .failure(.failure("The output path must be absolute: \(path)", code: .usage))
    }
    let url = URL(fileURLWithPath: expanded).standardizedFileURL
    var isFolder: ObjCBool = false
    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue {
      return .failure(.failure("\(url.path) is a folder. Give a file name.", code: .usage))
    }
    let folder = url.deletingLastPathComponent().path
    guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
      return .failure(.failure("The folder \(folder) doesn't exist.", code: .usage))
    }
    return .success(url)
  }

  static func iso(_ date: Date) -> String {
    let format = ISO8601DateFormatter()
    format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    format.timeZone = .current
    return format.string(from: date)
  }

  static func clock(_ date: Date) -> String {
    let format = DateFormatter()
    format.dateFormat = "HH:mm:ss"
    return format.string(from: date)
  }
}

extension ControlReply: Error {}

/// The analyzer going off USB and coming back, as a session's events: "gone" only once it has been there (a window just
/// opened has no picture yet: that's not gone), "back" only after "gone".
public struct PictureWatch: Sendable {
  private var seen = false
  private var gone = false
  /// When the picture stopped: analyzer.back waits for a picture after it.
  public private(set) var goneSince: Date?

  public init() {}

  /// The event for the picture as it is now, if there is one: analyzer.gone with why it stopped (`Status.why`) and the
  /// note the window shows; analyzer.back, once a picture came after it went (`newest`, when the latest came: a
  /// feeder's last picture from before can make the window look live a moment early), with where the picture comes
  /// from and the span (`span`, asked only then).
  public mutating func event(
    _ status: Status, newest: Date? = nil, span: () -> SweepRange? = { nil }
  ) -> ControlReply? {
    if status.note == nil {
      seen = true
      guard gone else { return nil }
      if let goneSince, let newest, newest <= goneSince { return nil }
      gone = false
      var event = ControlReply(ok: true)
      event.event = "analyzer.back"
      event.note = "The tinySA is back."
      event.source = status.source.isEmpty ? nil : status.source
      event.sweep = span()
      return event
    }
    guard seen, !gone else { return nil }
    gone = true
    goneSince = Date()
    var event = ControlReply(ok: true)
    event.event = "analyzer.gone"
    event.note = status.note
    event.reason = status.why ?? "other"
    return event
  }
}

/// A sweep's levels from its picture: the live trace's row in each column of the graph, through the scale its labels
/// say (read before, kept by their print, or read now), at the analyzer's points (each the column nearest it), a gap
/// in the trace filled from the columns beside it. Nil without a graph, its labels or a trace drawn.
struct ScreenScales {
  private var scales: [Int: GraphScale] = [:]

  mutating func levels(on screen: Snapshot, points: Int) -> [Double]? {
    guard points > 1, ScreenState.of(screen) == .graph, let graph = Graph.find(on: screen) else { return nil }
    let print = graph.labelPrint(on: screen)
    var scale = scales[print]
    if scale == nil {
      scale = (LabelCache.enabled ? LabelCache.shared.scale(for: print) : nil) ?? GraphScale.read(graph, on: screen)
      if let scale { scales[print] = scale }
    }
    guard let scale else { return nil }
    return Self.levels(rows: graph.traceRows(on: screen), scale: scale, points: points)
  }

  /// `rows`: the trace's row in each column of the graph (nil where none is drawn).
  static func levels(rows: [Int?], scale: GraphScale, points: Int) -> [Double]? {
    let known = rows.indices.filter { rows[$0] != nil }
    guard !known.isEmpty, points > 1 else { return nil }
    func row(at column: Int) -> Double {
      if let row = rows[column] { return Double(row) }
      let before = known.last { $0 < column }
      let after = known.first { $0 > column }
      switch (before, after) {
      case let (b?, a?):
        let f = Double(column - b) / Double(a - b)
        return Double(rows[b]!) * (1 - f) + Double(rows[a]!) * f
      case let (b?, nil): return Double(rows[b]!)
      case let (nil, a?): return Double(rows[a]!)
      default: return 0
      }
    }
    let last = rows.count - 1
    return (0..<points).map { i in
      let column = Int((Double(i) * Double(last) / Double(points - 1)).rounded())
      return (scale.level(atRow: row(at: column)) * 100).rounded() / 100
    }
  }
}

/// Frames given in order, each once: one no newer than the last given is passed over.
final class FrameOrder: @unchecked Sendable {
  private let lock = NSLock()
  private var last: Date?

  /// `give` for a frame of `time`, if it's newer than the last: under the lock, so frames go one at a time, in order.
  func next(_ time: Date, _ give: () -> Void) {
    lock.locked {
      if let last, time <= last { return }
      last = time
      give()
    }
  }
}

/// A hold's moments, noted as it changes (on whichever thread), in order.
final class MomentBox: @unchecked Sendable {
  private let lock = NSLock()
  private var moments = MomentList()

  func add(_ moment: PeakMoment) {
    lock.locked {
      if let last = moments.last, last.state == moment.state { return }  // the same: no change to note
      moments.append(PeakMoment(time: max(moment.time, moments.last?.time ?? moment.time), state: moment.state))
    }
  }

  var all: [PeakMoment] { lock.locked { moments.all } }
}

/// Lines to send, added on one thread and taken on another, in order.
final class LineQueue: @unchecked Sendable {
  private let lock = NSLock()
  private var lines: [ControlReply] = []

  func add(_ more: [ControlReply]) {
    guard !more.isEmpty else { return }
    lock.locked { lines += more }
  }

  func take() -> [ControlReply] {
    lock.locked {
      defer { lines.removeAll() }
      return lines
    }
  }
}

/// A session's events numbered as they go out (`seq`, from 1): a program sees one missed, or out of order.
public struct EventNumbers: Sendable {
  private var last = 0

  public init() {}

  public mutating func next(_ event: ControlReply) -> ControlReply {
    var event = event
    last += 1
    event.seq = last
    return event
  }
}

/// A span read on a thread of its own, waited for until a deadline.
final class SpanRead: @unchecked Sendable {
  private let lock = NSLock()
  private var span: SweepRange?
  private let done = DispatchSemaphore(value: 0)

  func finish(_ span: SweepRange?) {
    lock.locked { self.span = span }
    done.signal()
  }

  /// The span read, nil inside when it couldn't be; nil when the read isn't done by `deadline`.
  func wait(until deadline: Date) -> SweepRange?? {
    guard done.wait(timeout: .now() + max(deadline.timeIntervalSinceNow, 0)) == .success else { return nil }
    done.signal()  // for the next look
    return .some(lock.locked { span })
  }
}

/// A `peaks` request's own hold as the side list measures it (`PeakLog`): when each peak's signal was first and last
/// seen in the live sweeps, and in how many. The hold's changes come on the thread that adds its frames.
final class SeenPeaks: @unchecked Sendable {
  private let lock = NSLock()
  private var log = PeakLog()

  func update(_ state: PeakHold.State?) { lock.locked { _ = log.update(with: state) } }

  /// `reading` given its peak's times seen, Duration and sweeps: its row in the log, the same number near its column.
  func fill(_ reading: inout PeakReading, for peak: PeakHold.Peak, in graph: Graph) {
    let near = PeakLog.nearby(graph)
    let row = lock.locked {
      log.entries.last { $0.held && $0.number == peak.number && abs($0.column - peak.column) <= near }
    }
    guard let row, let first = row.firstSeen, let last = row.lastSeen, let duration = row.duration else { return }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    reading.firstSeen = iso.string(from: first)
    reading.lastSeen = iso.string(from: last)
    reading.durationSeconds = (duration * 10).rounded() / 10
    reading.sweeps = row.sweeps
  }
}
