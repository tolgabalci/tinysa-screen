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
  /// Says something in the window: a recording starting or saved.
  public var announce: ((String) -> Void)?
  /// The names of the programs recording now, for the window's subtitle.
  public var onRecordingsChange: (([String]) -> Void)?
  /// How long to wait for a live picture before giving up.
  public var pictureWait: TimeInterval = 15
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

  public init(session: Session, isApp: Bool, version: String) {
    self.session = session
    self.isApp = isApp
    self.version = version
  }

  /// Carries out a request; `cancelled` is asked while it waits (the asking program went away, Control-C).
  public func handle(_ request: ControlRequest, cancelled: () -> Bool = { false }) -> ControlReply {
    switch request.command {
    case "record": return record(request, cancelled: cancelled)
    case "capture": return capture(request)
    case "screenshot": return screenshot(request, cancelled: cancelled)
    case "sweep": return sweep(request, cancelled: cancelled)
    case "peaks": return peaks(request, cancelled: cancelled)
    case "status": return status()
    default:
      return .failure("Unknown command \"\(request.command)\": record, capture, screenshot, sweep, peaks or status")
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
    if let failure = waitForPicture(cancelled: cancelled) { return failure }
    guard let (snapshot, time) = session.recorder.latestSnapshot() else { return .failure("No picture yet") }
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
    var options = GIFOptions(
      scale: request.scale == 1 ? 1 : 2, showsDate: request.date ?? true, showsTime: request.time ?? true)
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
