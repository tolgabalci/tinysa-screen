import Foundation

/// What other programs can ask of tinySA Screen (the command line, AI agents, scripts): record a GIF for some seconds,
/// capture the seconds the app keeps, save a screenshot, or say what it sees. The same for the open app (asked through
/// its control socket) and for the command line on its own (its own session, without a window).
///
/// A recording or screenshot starts only from a live picture: one that stopped coming (the analyzer unplugged, a feeder
/// gone quiet) is waited for, then refused with the reason, never recorded stale. Whatever happens while it records is
/// in the reply's notes.
public final class Automation: @unchecked Sendable {
  public let session: Session
  /// Whether this is the open app (with its window), or the command line alone.
  public let isApp: Bool
  public let version: String
  /// The app's build (its bundle's CFBundleVersion), for `version`; nil built from source.
  public let build: String?
  /// Says something in the window: a recording starting or saved.
  public var announce: ((String) -> Void)?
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
  /// How long `peaks` waits for the screen's labels after its seconds, at most: long enough for the first read after
  /// a macOS update (42 s on an M2, from the start of the seconds), within the 120 s the command line gives the app.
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
  }

  /// Carries out a request; `cancelled` is asked while it waits (the asking program went away, Control-C).
  public func handle(
    _ request: ControlRequest, cancelled: () -> Bool = { false },
    send line: @escaping (ControlReply) -> Bool = { _ in true }
  ) -> ControlReply {
    // A request that would change the analyzer while another program holds it, or the person keeps it, waits or is
    // refused (`admit`).
    if let refusal = admit(request, cancelled: cancelled) { return refusal }
    // Requests that read pictures over time want the live screen (the command line's own session is quiet for
    // commands): on for them, as it was after.
    let wasLive = session.live
    if ["record", "capture", "peaks"].contains(request.command), !wasLive { session.live = true }
    defer { if !wasLive { session.live = false } }
    switch request.command {
    case "record": return record(request, cancelled: cancelled)
    case "capture": return capture(request)
    case "screenshot": return screenshot(request, cancelled: cancelled)
    case "sweep": return sweep(request, cancelled: cancelled)
    case "peaks": return peaks(request, cancelled: cancelled)
    case "status": return status()
    case "send": return send(request, cancelled: cancelled)
    case "escape": return escape(cancelled: cancelled)
    case "version": return versionReply()
    case "picture": return picture(request)
    case "session": return openSession(request, cancelled: cancelled, send: line)
    case "purpose": return purpose(request)
    case "on-end": return onEnd(request)
    case "close":
      guard let close = onClose else {
        var reply = ControlReply(ok: true)
        reply.note = "tinySA Screen's window isn't open"
        return reply
      }
      return close()
    default:
      return .failure(
        "Unknown command \"\(request.command)\": \(Self.commands.joined(separator: ", "))", code: .usage)
    }
  }

  /// The requests tinySA Screen takes.
  public static let commands = [
    "record", "capture", "screenshot", "sweep", "peaks", "send", "escape", "picture", "session", "purpose", "on-end",
    "close", "status", "version",
  ]

  /// What this copy can do, by names that stay the same from version to version: a program looks for the one it needs
  /// (`version`). "send-stdin" and the like are the command line's, which carries them out through these requests.
  public static let features = [
    "status", "sweep", "peaks", "screenshot", "screenshot-bare", "record", "capture", "send", "send-stdin", "escape",
    "picture", "version", "codes", "times", "session", "hold", "purpose", "on-end", "events", "wait", "show", "close",
  ]

  /// The window closing at a program's request (`close`): set by the app, which closes only a window a program
  /// opened, and says no while a recording, the editor or another program would be cut short.
  public var onClose: (() -> ControlReply)?

  /// The names of the programs recording through the app now.
  public var recordingsNow: [String] { lock.locked { recordingNames.values.sorted() } }

  // MARK: Sessions

  /// Whether a request would change the analyzer (or drive it): what a hold keeps from other programs.
  static func changesAnalyzer(_ request: ControlRequest) -> Bool {
    switch request.command {
    case "send", "escape", "picture": return true
    case "sweep", "record": return request.start != nil || request.stop != nil
    default: return false
    }
  }

  /// A request that would change the analyzer: let through, or refused, or waited with. Another program's hold makes
  /// it fail at once with busy (or wait as long as asked); the person keeping the analyzer, or recording in the window,
  /// makes it wait (until they let go, or as long as asked, then held), in line with the others waiting, the window
  /// naming them. A recording doesn't hold back a session made before it began: it records what that program does. A
  /// session the window ended gets held for good.
  private func admit(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply? {
    guard Self.changesAnalyzer(request) || (request.command == "session" && request.hold == true) else { return nil }
    let mine = request.session.flatMap(UUID.init(uuidString:))
    let entry = mine.flatMap(sessions.entry)
    if entry?.ended == true {
      return .failure("The person at tinySA Screen's window took the tinySA back: this session's hold is over", code: .held)
    }
    let deadline = request.wait.map { Date().addingTimeInterval(max(0, $0)) }
    var place: UUID?
    defer { if let place { sessions.stopWaiting(place) } }
    while true {
      let holder = sessions.holder.flatMap { $0.id == mine ? nil : $0 }
      let kept = sessions.keptByPerson
      let recording = sessions.personRecordingSince.map { since in entry.map { $0.opened >= since } ?? true } ?? false
      let first = place.map(sessions.isFirst) ?? true
      if holder == nil, !kept, !recording, first { return nil }
      if let holder, deadline == nil || Date() > deadline! {
        var reply = ControlReply.failure(
          "\(holder.name)\(holder.pid.map { " (process \($0))" } ?? "") holds the tinySA"
            + (holder.purpose.map { ": \($0)" } ?? ""), code: .busy)
        reply.holder = holder.holder
        return reply
      }
      if holder == nil, kept || recording {
        if let deadline, Date() > deadline {
          return .failure(
            kept
              ? "The person at tinySA Screen's window keeps the tinySA to themselves for now"
              : "The person at tinySA Screen's window is recording: changes to the tinySA wait until it's done",
            code: .held)
        }
        if let place {
          sessions.waits(place, forRecording: !kept)
        } else {
          place = sessions.startWaiting(entry?.name ?? request.name ?? "A program", forRecording: !kept)
        }
      }
      if cancelled() { return .failure("Cancelled", code: .failed) }
      Thread.sleep(forTimeInterval: 0.2)
    }
  }

  /// A session: the program named in the window (and what for) as long as its connection stays open, holding the
  /// analyzer with hold. Its first line says it's made; then its events (`Sessions`), the analyzer going off USB and
  /// coming back; when the program goes, its end commands are sent.
  private func openSession(_ request: ControlRequest, cancelled: () -> Bool, send: (ControlReply) -> Bool) -> ControlReply {
    let id = UUID()
    let entry = Sessions.Entry(
      id: id, name: request.name ?? "a program", pid: request.pid, purpose: request.purpose, holds: request.hold == true)
    sessions.add(entry)
    var first = ControlReply(ok: true)
    first.session = id.uuidString
    first.holder = entry.holder
    first.app = isApp
    var connected = session.status.note == nil
    if send(first) {
      while !cancelled() {
        for event in sessions.takeEvents(id) where !send(event) { break }
        let now = session.status.note == nil
        if now != connected {
          connected = now
          var event = ControlReply(ok: true)
          event.event = now ? "back" : "gone"
          event.note = now ? "The tinySA is back" : session.status.note
          if !send(event) { break }
        }
        Thread.sleep(forTimeInterval: 0.1)
      }
    }
    // Ended: its end commands sent (as long as the analyzer is there for them), the window told.
    let lines = sessions.remove(id)
    if !lines.isEmpty, lines.allSatisfy({ AnalyzerConsole.problem(with: $0) == nil }) {
      _ = session.console(lines)
    }
    var last = ControlReply(ok: true)
    last.event = "closed"
    return last
  }

  /// What a session is for now, as the window says it.
  private func purpose(_ request: ControlRequest) -> ControlReply {
    guard let id = request.session.flatMap(UUID.init(uuidString:)) else {
      return .failure("Which session: purpose goes with the session it describes", code: .usage)
    }
    guard sessions.update(id, { $0.purpose = request.purpose ?? request.output }) else {
      return .failure("No such session (it has ended)", code: .usage)
    }
    return ControlReply(ok: true)
  }

  /// Console commands to send when the session ends, however it ends: the analyzer put back as the program wants it.
  private func onEnd(_ request: ControlRequest) -> ControlReply {
    guard let id = request.session.flatMap(UUID.init(uuidString:)) else {
      return .failure("Which session: on-end goes with the session it ends", code: .usage)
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
      return .failure("No such session (it has ended)", code: .usage)
    }
    return ControlReply(ok: true)
  }

  /// How often a picture is taken while there's no live screen: set with sweeps or every (either, both, or 0 and 0
  /// for never), or just read. The reply says the rate and what the last picture cost.
  private func picture(_ request: ControlRequest) -> ControlReply {
    if request.sweeps != nil || request.every != nil {
      if let sweeps = request.sweeps, sweeps < 0 { return .failure("sweeps: 0 or more", code: .usage) }
      if let every = request.every, every < 0 { return .failure("every: 0 or more seconds", code: .usage) }
      session.pictureRate = (request.sweeps ?? 0, request.every ?? 0)
    }
    var reply = ControlReply(ok: true)
    let rate = session.pictureRate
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
    reply.features = Self.features
    return reply
  }

  /// Console commands from another program, sent as typed at the analyzer's console (`AnalyzerConsole`), in order:
  /// each one's reply and times, stopping at one the analyzer refuses. Through the window when it's open, over the
  /// analyzer's USB here otherwise (or borrowed from a program feeding pictures).
  private func send(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    let lines = (request.lines ?? []).map { $0.trimmingCharacters(in: .whitespaces) }
    guard !lines.isEmpty else { return .failure("Which commands: one or more, as typed at the tinySA's console", code: .usage) }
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
    switch session.console(lines) {
    case .failure(let error):
      return .failure(error.description, code: Self.code(error))
    case .success(let run):
      var reply = ControlReply(ok: run.stopped == nil)
      reply.replies = run.sent.map {
        CommandReply(command: $0.command, reply: $0.reply, t0: Self.seconds($0.t0), t1: Self.seconds($0.t1))
      }
      reply.t0 = run.sent.first.map { Self.seconds($0.t0) }
      reply.t1 = run.sent.last.map { Self.seconds($0.t1) }
      if let stopped = run.stopped {
        reply.error = stopped.reason
        reply.code = stopped.code.rawValue
        reply.command = lines[stopped.index]
      }
      return reply
    }
  }

  /// The window's "back to the main screen", for programs: the analyzer's own touches, a number keypad's erase key or
  /// beside a menu, each waited for on the next picture, until its graph shows (24 touches and 15 s at most).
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
    while true {
      // The screen now: over USB a capture (after the touch before), from a feeder its latest picture.
      let screen: Snapshot
      let time: Date
      switch session.screenNow() {
      case .some(.success(let now)):
        screen = now
        time = Date()
      case .some(.failure(let error)):
        return .failure(error.description, code: Self.code(error))
      case .none:
        guard let (latest, at) = session.recorder.latestSnapshot() else {
          return .failure("No picture yet", code: .unavailable)
        }
        screen = latest
        time = at
      }
      let state = ScreenState.of(screen)
      switch state {
      case .graph:
        var reply = ControlReply(ok: true)
        reply.note = touches == 0 ? "Nothing was open on the tinySA's screen" : "Back on the graph after \(touches) touches"
        reply.t0 = Self.seconds(t0)
        reply.t1 = Self.seconds(Date())
        return reply
      case .keypad:
        return .failure("A keypad for a name is open on the tinySA: its own keys close it", code: .keypad)
      case .numberKeypad, .menu:
        if touches >= 24 || Date().timeIntervalSince(started) > 15 {
          return .failure("The tinySA's screen didn't come back to its graph", code: .failed)
        }
        if cancelled() { return .failure("Cancelled", code: .failed) }
        guard let (x, y) = state.escapeTap(on: screen) else { return .failure("Nothing to tap", code: .failed) }
        session.touch(x: x, y: y)
        session.release(x: x, y: y)
        touches += 1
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

  private func record(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    guard let seconds = request.seconds, seconds >= 1, seconds <= FrameRecorder.longestAllowed else {
      return .failure("How long to record: 1 to \(Int(FrameRecorder.longestAllowed)) seconds")
    }
    let output: URL
    switch Self.output(request.output) {
    case .success(let url): output = url
    case .failure(let message): return message
    }
    let target: SweepRange?
    switch Self.span(request) {
    case .success(let span): target = span
    case .failure(let message): return message
    }
    if let failure = waitForPicture(cancelled: cancelled) { return failure }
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
        return .failure("The span couldn't be set: \(error)")
      case .success(let change):
        if request.restore ?? true, !change.before.matches(change.after) { restore = change.before }
        notes.append("Swept \(change.after.label)")
      }
      waitForFrames(after: Date(), count: 2, cancelled: cancelled)
    }
    /// The span put back (on every way out), and what came of it in the notes.
    func putBack() {
      if let spanToRestore = restore {
        restore = nil
        switch session.sweep(spanToRestore) {
        case .success: notes.append("Put back \(spanToRestore.label)")
        case .failure(let error):
          notes.append("\(spanToRestore.label) couldn't be put back: \(error)")
          announce?("The span \(spanToRestore.label) couldn't be put back: \(error)")
        }
      }
      giveBackSpan(lease)
      lease = nil
    }
    defer { putBack() }
    let recorder = session.recorder
    let id = recorder.begin(longest: seconds)
    let name = request.name ?? "another program"
    changeRecordings { $0[id] = name }
    announce?("Recording \(Int(seconds)) s for \(name)…")
    var lastNote: String?
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
      if cancelled() {
        _ = recorder.end(id)
        changeRecordings { $0[id] = nil }
        announce?("Recording for \(name) cancelled")
        return .failure("Cancelled")
      }
      let note = session.status.note
      if note != lastNote {
        if let note { notes.append("\(Self.clock(Date())): \(note)") }
        else if lastNote != nil { notes.append("\(Self.clock(Date())): the picture came back") }
        lastNote = note
      }
      Thread.sleep(forTimeInterval: min(0.1, max(0, end.timeIntervalSinceNow)))
    }
    let clip = recorder.end(id)
    changeRecordings { $0[id] = nil }
    putBack()
    guard let clip else { return .failure("Nothing was recorded: no picture came") }
    var reply = save(clip, request: request, to: output)
    if reply.ok {
      if !notes.isEmpty { reply.notes = notes }
      announce?("Saved \(output.lastPathComponent) for \(name)")
    }
    return reply
  }

  private func capture(_ request: ControlRequest) -> ControlReply {
    guard isApp else {
      return .failure(
        "tinySA Screen isn't open: capture saves the seconds its window keeps. Open the app, or use record.")
    }
    let output: URL
    switch Self.output(request.output) {
    case .success(let url): output = url
    case .failure(let message): return message
    }
    let recorder = session.recorder
    guard recorder.keepRecent > 0 else {
      return .failure("tinySA Screen keeps no seconds: choose how many in its Settings › Recording › Keep in memory")
    }
    if let seconds = request.seconds, seconds < 1 { return .failure("How many seconds: at least 1") }
    guard let clip = recorder.recent(request.seconds), clip.duration >= 1 else {
      return .failure("Nothing to capture yet: no picture has come")
    }
    var reply = save(clip, request: request, to: output)
    if reply.ok {
      if let seconds = request.seconds, seconds > clip.duration + 0.5 {
        reply.notes = ["Only \(Int(clip.duration)) seconds were kept"]
      }
      announce?("Saved \(output.lastPathComponent) for \(request.name ?? "another program")")
    }
    return reply
  }

  private func screenshot(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    let output: URL
    switch Self.output(request.output) {
    case .success(let url): output = url
    case .failure(let message): return message
    }
    if let failure = waitForPicture(cancelled: cancelled) {
      var reply = failure
      reply.code = ControlReply.Code.unavailable.rawValue
      return reply
    }
    // The screen as it is after everything sent before (over USB, a capture now); from a feeder, its latest picture.
    let snapshot: Snapshot
    let time: Date
    switch session.screenNow() {
    case .some(.success(let now)):
      snapshot = now
      time = Date()
    case .some(.failure(let error)):
      return .failure(error.description, code: Self.code(error))
    case .none:
      guard let (latest, at) = session.recorder.latestSnapshot() else { return .failure("No picture yet", code: .unavailable) }
      snapshot = latest
      time = at
    }
    let scale = request.scale == 2 ? 2 : 1
    let picture = scale == 1 ? snapshot : GIF.still(snapshot, at: time, options: GIFOptions(scale: 2, showsDate: false, showsTime: false))
    guard let png = picture.png() else { return .failure("The picture couldn't be made") }
    do {
      try png.write(to: output, options: .atomic)
    } catch {
      return .failure("Couldn't write \(output.path): \(error.localizedDescription)")
    }
    var reply = ControlReply(ok: true)
    reply.file = output.path
    reply.bytes = png.count
    reply.width = picture.width
    reply.height = picture.height
    reply.start = Self.iso(time)
    reply.source = session.status.source
    return reply
  }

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
    case .failure(let error): return .failure(error.description)
    case .success(let change):
      var reply = ControlReply(ok: true)
      reply.source = session.status.source
      if target != nil {
        reply.sweep = change.after
        reply.previousSweep = change.before
        announce?("\(request.name ?? "Another program") set the tinySA to \(change.after.label)")
      } else {
        reply.sweep = change.before
      }
      return reply
    }
  }

  /// The highest peaks of the live trace over some seconds (10 by default), held from the screen as the app's peak hold
  /// does: without asking the analyzer anything, so it works on fed pictures too.
  private func peaks(_ request: ControlRequest, cancelled: () -> Bool) -> ControlReply {
    let seconds = request.seconds ?? 10
    guard seconds >= 1, seconds <= 600 else { return .failure("How long to watch: 1 to 600 seconds") }
    if let failure = waitForPicture(cancelled: cancelled) { return failure }
    guard session.status.instrument != .nanoVNA else { return .failure("Peaks are for a tinySA's spectrum") }
    let hold = PeakHold()
    hold.peakCount = min(max(request.count ?? 5, 1), 9)
    let token = session.onFrame { snapshot, time in hold.add(snapshot, at: time) }
    // The screen as it is now first: a slow sweep may not finish within the seconds asked.
    if let (snapshot, time) = session.recorder.latestSnapshot() { hold.add(snapshot, at: time) }
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
      if cancelled() {
        session.removeFrameHandler(token)
        return .failure("Cancelled")
      }
      Thread.sleep(forTimeInterval: min(0.1, max(0, end.timeIntervalSinceNow)))
    }
    session.removeFrameHandler(token)
    // The labels are read in the background as the frames come: a read still under way is waited for (the first one
    // after a macOS update takes most of a minute, and one given up would leave the next run to start it over), and
    // labels still unread are read once more from the latest frame.
    let watched = Date()
    let (held, stillReading) = hold.labelsRead(by: watched.addingTimeInterval(Self.labelsWait), cancelled: cancelled)
    if cancelled() { return .failure("Cancelled") }
    guard let state = held else { return .failure("No graph on the screen: a menu over it?") }
    var reply = ControlReply(ok: true)
    reply.source = session.status.source
    reply.seconds = seconds
    guard let scale = state.scale else {
      reply.notes = [
        stillReading
          ? "The screen's labels were still being read \(Int(Self.labelsWait)) s later, so frequencies and levels are "
            + "unknown: the Mac's text recognition prepares itself for tinySA Screen the first time (after a macOS "
            + "update, say), which can take minutes on a busy Mac. More seconds give it the time."
          : "The screen's labels couldn't be read, so frequencies and levels are unknown: a menu over them?"
      ]
      reply.peaks = []
      return reply
    }
    let late = Date().timeIntervalSince(watched)
    if late >= 5 {
      reply.notes = [
        "The screen's labels took \(Int(late.rounded())) s more to read: the Mac's text recognition prepares itself "
          + "for tinySA Screen the first time (after a macOS update, say)."
      ]
    }
    reply.sweep = SweepRange(start: scale.start, stop: scale.stop)
    reply.resolution = Resolution(
      hertz: (scale.stop - scale.start) / Int64(max(state.graph.right - state.graph.left - 1, 1)),
      decibels: (abs(scale.perRow) * 100).rounded() / 100)
    reply.peaks = state.peaks.compactMap { peak in
      guard let frequency = peak.frequency, let level = peak.level else { return nil }
      return PeakReading(frequency: frequency, level: (level * 10).rounded() / 10)
    }
    return reply
  }

  private func status() -> ControlReply {
    let status = session.status
    var reply = ControlReply(ok: true)
    reply.app = isApp
    reply.version = version
    reply.devices = DeviceFinder.instruments().map { "\($0.product) at \($0.path)" }
    if let feed = FeedState.current() { reply.feeder = "\(feed.name ?? "a program") (\(feed.state))" }
    if let borrow = BorrowRequest.current() { reply.borrower = "\(borrow.name) (process \(borrow.pid))" }
    guard isApp else { return reply }
    reply.source = status.source
    reply.picture = status.note == nil
    reply.usb = status.controllable
    reply.note = status.note
    reply.keptSeconds = session.recorder.keepRecent
    reply.availableSeconds = (session.recorder.recentSeconds() * 10).rounded() / 10
    reply.recordings = session.recorder.recordingCount
    reply.editing = editing
    return reply
  }

  // MARK: Helpers

  /// The span a screen's labels say ("START 902.000000MHz … STOP 928.000000MHz"), or nil when they can't be read.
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
            ? "\(feeder) has the tinySA and doesn't lend it: set the span there"
            : status.note.map { "\(feeder) can't lend the tinySA now: \($0)" } ?? "the span can be set only on a tinySA Ultra"
        } ?? "the span can be set only on a tinySA Ultra on USB here"
      return .failure(.failure("The span can't be set: \(why)"))
    }
    return lock.locked {
      guard spanHolder == nil else {
        return .failure(.failure("Another request has set the span for its recording: try again when it's done"))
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
    case (_?, _?): return .failure(.failure("The span's start must be below its stop"))
    default: return .failure(.failure("A span needs both a start and a stop"))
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
      if cancelled() { return .failure("Cancelled") }
      if Date() > deadline {
        return .failure("No picture: \(session.status.note ?? "nothing came from the tinySA")")
      }
      Thread.sleep(forTimeInterval: 0.1)
    }
  }

  private func save(_ clip: Clip, request: ControlRequest, to output: URL) -> ControlReply {
    // Everything the strip can say, unless asked not to: the date, the time, how far in, the bar, the speed.
    var options = GIFOptions(
      scale: request.scale == 1 ? 1 : 2, showsDate: request.date ?? true, showsTime: request.time ?? true,
      showsElapsed: request.elapsed ?? true, showsProgress: request.progress ?? true,
      showsSpeed: request.speedIndicator ?? true)
    let source = session.status.source
    options.comment = [source.isEmpty ? nil : source, "\(Self.iso(clip.start)) to \(Self.iso(clip.end))", "tinySA Screen \(version)"]
      .compactMap { $0 }.joined(separator: " · ")
    guard let gif = GIF.make(clip, options: options) else { return .failure("The GIF couldn't be made") }
    do {
      try gif.data.write(to: output, options: .atomic)
    } catch {
      return .failure("Couldn't write \(output.path): \(error.localizedDescription)")
    }
    var reply = ControlReply(ok: true)
    reply.file = output.path
    reply.bytes = gif.data.count
    reply.width = gif.width
    reply.height = gif.height
    reply.seconds = (gif.duration * 100).rounded() / 100
    reply.frames = clip.frames.count
    reply.images = gif.images
    reply.start = Self.iso(clip.start)
    reply.end = Self.iso(clip.end)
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
    guard let path, !path.isEmpty else { return .failure(.failure("Where to save it: an output path")) }
    let expanded = (path as NSString).expandingTildeInPath
    guard expanded.hasPrefix("/") else { return .failure(.failure("The output path must be absolute: \(path)")) }
    let url = URL(fileURLWithPath: expanded).standardizedFileURL
    var isFolder: ObjCBool = false
    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue {
      return .failure(.failure("\(url.path) is a folder: give a file name"))
    }
    let folder = url.deletingLastPathComponent().path
    guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
      return .failure(.failure("No folder \(folder)"))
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
