import CoreGraphics
import Foundation
import os

/// What the window shows besides the picture.
public struct Status: Equatable, Sendable {
  /// The notes of no tinySA on USB: none found, and the one that was there gone. The window has a scene for them
  /// (`ConnectSceneRule`), and programs get the words.
  public static let notFound = "No tinySA found. Connect it with a USB cable and switch it on."
  public static let disconnected = "The tinySA was disconnected. Plug it in again, or switch it on."

  /// Where the picture comes from, for `tinysa-screen status` and a GIF's comment: the analyzer and its firmware, or
  /// the feeding program.
  public var source: String
  /// Why no live picture comes, shown over the picture; nil while it is live.
  public var note: String?
  /// The note's cause in a word a program can act on (a session's analyzer.gone): "usb" (unplugged, switched off),
  /// "lent" (to another program), "in-use" (another program has its port), "not-answering", "feeder-quiet" (the
  /// feeding program's pictures stopped); nil while live, or when starting.
  public var why: String?
  /// Whether clicks reach the analyzer as taps (live over USB).
  public var controllable: Bool
  /// Whether the analyzer's span can be set from here (live over USB, a tinySA Ultra: the original tinySA has two
  /// inputs for different bands, which a span alone can't choose).
  public var tunable: Bool
  /// The instrument on USB (nil for a feeding program's pictures, or none): only a tinySA's screen is a spectrum.
  public var instrument: Instrument?
  #if !STORE_EDITION
    /// The program feeding the pictures, by name; nil when they come from the analyzer on USB (or none come).
    public var feeder: String?
    /// Whether the feeding program holds a tinySA Ultra and can lend it for a moment: a span or the analyzer's markers
    /// set from here borrow it (`OwnBorrow`), as a feeder that lends the analyzer lets any program do.
    public var borrowable: Bool
    /// What a feeder that follows the window's choice of the analyzer's own markers has done ("on" or "off",
    /// `FeedMarkers`); nil from one that doesn't, or with no feeder.
    public var feederMarkers: String?
    /// False for a feeder that was asked for the analyzer and didn't lend it, and hasn't been seen lending since: its
    /// markers are its own (`borrowable` comes back after a minute, for spans to be tried again).
    public var lends: Bool
  #else
    // No program feeds the store edition (`Edition`): what's said of one never changes, so the program holds none of the
    // window's words about it.
    @inlinable public var feeder: String? { nil }
    @inlinable public var borrowable: Bool { false }
    @inlinable public var feederMarkers: String? { nil }
    @inlinable public var lends: Bool { true }
  #endif

  public init(
    source: String, note: String?, why: String? = nil, controllable: Bool, tunable: Bool = false,
    instrument: Instrument? = nil, feeder: String? = nil, borrowable: Bool = false, feederMarkers: String? = nil,
    lends: Bool = true
  ) {
    self.source = source
    self.note = note
    self.why = note == nil ? nil : why
    self.controllable = controllable
    self.tunable = tunable
    self.instrument = instrument
    #if !STORE_EDITION
      self.feeder = feeder
      self.borrowable = borrowable
      self.feederMarkers = feederMarkers
      self.lends = lends
    #endif
  }

  /// Whether a span or the analyzer's markers can be set from here: over USB, or by borrowing it from its feeder.
  public var settable: Bool { tunable || borrowable }
}

/// Told on the main thread.
@MainActor
public protocol SessionDelegate: AnyObject {
  func session(_ session: Session, show image: CGImage)
  func session(_ session: Session, status: Status)
}

/// Keeps the window's picture coming: from a tinySA on USB (its live screen after `refresh on`, or on firmware without
/// it a capture after every sweep), or from a program that feeds pictures; and lets go of the analyzer while another
/// program borrows it. Runs on a thread of its own and tells its delegate on the main thread.
public final class Session {
  public weak var delegate: SessionDelegate?
  /// Frames of the screen for GIFs: one after each sweep is drawn (or each picture fed).
  public let recorder = FrameRecorder()

  /// Calls `handler` with each frame (the screen after a sweep, or a fed picture), in order, on the session's frames
  /// queue (not the thread reading the analyzer), until the returned token is passed to `removeFrameHandler`.
  public func onFrame(_ handler: @escaping @Sendable (Snapshot, Date) -> Void) -> UUID {
    let token = UUID()
    lock.locked { frameHandlers.append((token, handler)) }
    return token
  }

  /// No more frames to `token`'s handler, none of those taken before still on their way to it once this returns.
  public func removeFrameHandler(_ token: UUID) {
    lock.locked { frameHandlers.removeAll { $0.token == token } }
    drainFrames()
  }

  /// Each frame taken so far stored (`recorder`) and handed to those who want frames: before a recording's clip is cut,
  /// or a hold read as it is now.
  public func drainFrames() {
    guard DispatchQueue.getSpecific(key: Self.framesKey) == nil else { return }  // on it already: all before done
    frames.sync {}
  }

  /// Calls `handler` with each sweep's levels a program read (`data 2`: the live trace), when that sweep was done, the
  /// span when the analyzer said it, and which sweep it was (as `sweepsSeen` counts them), on the session's thread and
  /// without the session's lock, until the token is passed to `removeLevelsHandler`.
  public func onLevels(
    _ handler: @escaping @Sendable (_ levels: [Double], _ done: Date, _ span: SweepRange?, _ sweep: Int) -> Void
  ) -> UUID {
    let token = UUID()
    lock.locked { levelsHandlers.append((token, handler)) }
    return token
  }

  public func removeLevelsHandler(_ token: UUID) {
    lock.locked { levelsHandlers.removeAll { $0.token == token } }
  }

  /// The sweeps the analyzer has made since the session began, as far as can be told: those drawn on the live screen,
  /// and those programs' waitscans ran with it off.
  public var sweepsSeen: Int { lock.locked { sweepCount } }
  /// Whether a program reads every sweep's levels now (`data 2`): one of the latest two sweeps seen read.
  public var levelsReadEverySweep: Bool { lock.locked { levelsHeardAt.map { sweepCount - $0 <= 2 } ?? false } }

  /// The sweeps whose drawing ended after `from` and by `to` (their frames taken then: a recording's, `peaks`'
  /// seconds), and how many of them no program's `data 2` read. Counted sweep by sweep: none is taken for another.
  public func sweeps(endedAfter from: Date, by to: Date) -> (seen: Int, unread: Int) {
    let (seen, unread) = sweepsUnread(endedAfter: from, by: to)
    return (seen, unread.count)
  }

  /// As `sweeps(endedAfter:by:)`: how many, and those not read, each with when it ended (for the Mac's log).
  public func sweepsUnread(endedAfter from: Date, by to: Date) -> (seen: Int, unread: [(sweep: Int, ended: Date)]) {
    lock.locked { Self.unread(ends: sweepEnds, read: sweepsRead, endedAfter: from, by: to) }
  }

  /// The sweeps whose drawing ended after `from` and by `to`, in order: those a recording of those moments shows.
  public func sweepsShown(endedAfter from: Date, by to: Date) -> [Int] {
    lock.locked { sweepEnds.filter { $0.value > from && $0.value <= to }.keys.sorted() }
  }

  /// When a sweep's drawing ended, once that's noted (a moment after its last region, or as the next one begins).
  public func sweepEnded(_ sweep: Int) -> Date? { lock.locked { sweepEnds[sweep] } }

  /// Keeps each sweep's end from `sweep` on, however many come, until the token is passed to `releaseSweepEnds`: a
  /// recording of hours counts every sweep it shows. Otherwise the latest 2,000 or so are kept.
  public func keepSweepEnds(from sweep: Int) -> UUID {
    let token = UUID()
    lock.locked { sweepEndsKept[token] = sweep }
    return token
  }

  public func releaseSweepEnds(_ token: UUID) {
    lock.locked { _ = sweepEndsKept.removeValue(forKey: token) }
  }

  /// The sweeps among `ends` that ended after `from` and by `to`, and those of them not `read`: a sweep is read once
  /// its levels were handed on, so one whose read is still on its way when it's asked (the wait for it over, `waitForReadsInFlight`)
  /// is unread, its levels in nothing counted.
  static func unread(
    ends: [Int: Date], read: Set<Int>, endedAfter from: Date, by to: Date
  ) -> (seen: Int, unread: [(sweep: Int, ended: Date)]) {
    let inside = ends.filter { $0.value > from && $0.value <= to }
    let unread = inside.filter { !read.contains($0.key) }.map { (sweep: $0.key, ended: $0.value) }
      .sorted { $0.sweep < $1.sweep }
    return (inside.count, unread)
  }

  /// Until each `data 2` sent with a drawing has its reply, or the session gives it up (it waits a few sweeps' time,
  /// `replyWait`, and a port gone or the session stopping ends every read): what's held from the reads is then all of
  /// it. A drawing held up half way (the Mac busy, the analyzer waiting on USB) can look over while its read is still on
  /// its way. Up to 1.7 the wait was 2 s, and a reply after it left its sweep unread, its peaks from the screen.
  public func waitForReadsInFlight() {
    while lock.locked({ !readsInFlight.isEmpty && !stopping }) { Thread.sleep(forTimeInterval: 0.05) }
  }

  public init() {
    frames.setSpecific(key: Self.framesKey, value: true)
  }

  /// Frames are stored and handed out here, one after another, not on the thread reading the analyzer: packing a frame
  /// (LZFSE), the window's peak hold, a recording's, what covers the graph take their time without holding up the
  /// reading. On a busy Mac they took a quarter of its time, the analyzer waiting on USB meanwhile.
  private let frames = DispatchQueue(label: "io.github.tolgabalci.tinysa-screen.frames", qos: .userInitiated)
  private static let framesKey = DispatchSpecificKey<Bool>()
  /// Frames waiting on the queue, and their pixels' bytes: past `framesWaitingBytes` (the Mac minutes behind), a frame
  /// is let go rather than kept, and the window says so (`onFramesLetGo`). Up to 1.7, 40 frames: a busy Mac a few
  /// seconds behind lost the peaks of the sweeps let go, with nothing in the window to say so. A frame that waits comes
  /// late and still gives its labels.
  private var framesQueued = 0
  private var framesQueuedBytes = 0
  private var framesLetGo = 0
  /// Half a gigabyte: about 850 of the tinySA's pictures, minutes of sweeps.
  static let framesWaitingBytes = 512 << 20
  /// Frames were let go, the Mac too far behind: how many so far. Called from the reading thread.
  public var onFramesLetGo: (@Sendable (Int) -> Void)? {
    get { lock.locked { framesLetGoHandler } }
    set { lock.locked { framesLetGoHandler = newValue } }
  }
  private var framesLetGoHandler: (@Sendable (Int) -> Void)?
  /// When frames were let go, the latest thousand: a recording's or a capture's count them among its seconds.
  private var letGoTimes: [Date] = []
  /// The most frames that waited on the queue at once since the session began.
  private var framesDeepest = 0

  /// Frames let go from `start` to `end` (the Mac far behind, `framesWaitingBytes` waiting already): a GIF of those seconds
  /// skips them.
  public func framesLetGo(from start: Date, to end: Date) -> Int {
    lock.locked { letGoTimes.filter { $0 >= start && $0 <= end }.count }
  }

  /// The most frames that waited on the queue at once so far.
  public var framesQueueDeepest: Int { lock.locked { framesDeepest } }

  /// Whether pictures are wanted live (the analyzer's live screen), or only now and then: off for the command line
  /// sending commands with no window to show them. Live again when a request needs pictures (peaks, a recording).
  public var live: Bool {
    get { lock.locked { wantsLive } }
    set { lock.locked { wantsLive = newValue } }
  }

  /// Keeps the analyzer against other programs' requests to borrow it (`~/.tinysa-busy`): the command line's own
  /// session holding it for a program (`send --stdin --hold`), which mustn't let go in the middle of its work.
  public var keepsAnalyzer: Bool {
    get { lock.locked { keeping } }
    set { lock.locked { keeping = newValue } }
  }

  /// While a program has paused the analyzer (or `live` is off), how often a picture is taken after its commands (the
  /// window's picture, and a GIF's frames): every so many sweeps it runs (`waitscan`), or every so many seconds; 0 and
  /// 0, never. Every 5 s unless a program says.
  public var pictureRate: (sweeps: Int, seconds: TimeInterval) {
    get { lock.locked { quietPictures } }
    set { lock.locked { quietPictures = (max(0, newValue.sweeps), max(0, newValue.seconds)) } }
  }

  /// How long the last picture in quiet took (a whole capture), in seconds; nil before one.
  public var lastPictureCost: TimeInterval? { lock.locked { pictureCost } }

  /// The instruments on USB (others in tests, which never open the analyzer on the Mac they run on).
  var devices: @Sendable () -> [Device] = { DeviceFinder.instruments() }
  /// The other programs with a port open, nil when that isn't known (others in tests).
  #if !STORE_EDITION
    var portUsers: @Sendable (String) -> [String]? = { PortUsers.of($0) }
    /// How long the session waits for who has the port before the window says it's checking (shorter in tests).
    var portUsersNote: TimeInterval = PortUsers.slow
  #else
    // The sandbox keeps who has the port from the app: one that another program has open refuses to open (`busy`).
    var portUsers: @Sendable (String) -> [String]? = { _ in [] }
    var portUsersNote: TimeInterval = 5
  #endif

  /// When the latest picture came (the recorder's latest frame keeps its first time while the screen stays the same).
  public var pictureCame: Date? { lock.locked { pictureCameAt } }
  private var pictureCameAt: Date?

  /// The analyzer on USB here, as it said when connected: its model, firmware and port (nil while none is).
  public struct Analyzer: Equatable, Sendable {
    public var model: String
    public var firmware: String
    public var port: String
  }
  public var analyzer: Analyzer? { lock.locked { connected } }
  private var connected: Analyzer?

  /// The span the analyzer last said it sweeps (`sweep`, asked by tinySA Screen or a program), and when: nil once it may
  /// have changed since (a span set through the console) or the analyzer went.
  public var spanRead: (span: SweepRange, at: Date)? { lock.locked { lastSpan } }
  private var lastSpan: (span: SweepRange, at: Date)?

  /// What the window would show besides the picture, now: readable from any thread.
  public var status: Status {
    lock.locked { currentStatus } ?? Status(source: "", note: "Starting…", controllable: false)
  }

  /// What a recording or a capture from `start` to `end` says of the picture: each time it stopped, in the window's
  /// words, and each time it came back (`PictureLog`).
  public func pictureNotes(from start: Date, to end: Date) -> [String] {
    lock.locked { pictureLog }.notes(from: start, to: end)
  }
  private var pictureLog = PictureLog()

  // MARK: The main thread's side

  public func start() {
    let thread = Thread { [weak self] in self?.run() }
    thread.name = "tinySA session"
    thread.qualityOfService = .userInitiated
    thread.start()
  }

  /// Lets go of the analyzer properly (its live screen turned off), waiting at most `timeout` seconds.
  public func stop(timeout: TimeInterval = 2) {
    lock.locked { stopping = true }
    _ = finished.wait(timeout: .now() + timeout)
  }

  /// A tap on the analyzer's screen, at a pixel of it: `touch` while the button is down (again as it moves),
  /// `release` when it comes up. Typed on the analyzer's console over USB, or, while a feeder that passes taps on has
  /// the analyzer, written for it to type (`FeedTaps`). The release goes up no sooner than `shortestTouch` after the
  /// touch went down.
  public func touch(x: Int, y: Int) { tap("touch", x, y) }
  public func release(x: Int, y: Int) { tap("release", x, y) }

  /// Clicks passed on and not typed on the analyzer's console yet, or one typed within `recently` seconds, whose
  /// picture may not show yet: a key typed for the keypad they open waits for it (the window's `keypadKey`).
  public func clicksOnTheirWay(recently: TimeInterval = 1.5) -> Bool {
    lock.locked { !taps.isEmpty || tapTyped.map { Date().timeIntervalSince($0) < recently } == true }
  }

  /// A value typed in the window for the tinySA's open number keypad ("915M"): `text VALUE` typed on its console after
  /// the taps clicked before it, which sets the value as the keypad's own unit key would and closes the keypad
  /// (`NumberKeypad`). Typed only while the copy of the screen shows a number keypad as it goes: sent with none open,
  /// the firmware would set the last keypad's value and close the next keypad opened at once. `done` says whether it
  /// went, on the session's thread. False at once (and `done` never told) while a feeder has the analyzer: its taps
  /// file is for touches.
  @discardableResult
  public func enter(_ value: String, done: @escaping @Sendable (Bool) -> Void) -> Bool {
    lock.locked {
      guard !feedTaps else { return false }
      typed.append((value, done))
      return true
    }
  }

  /// The shortest a touch is held. The analyzer sees a touch only when its UI next looks, once its sweep has stopped for
  /// it and its screen is drawn, which with the live screen on takes up to a few tenths of a second, and a release that
  /// comes first takes the touch with it. On a tinySA Ultra with firmware v1.4-333, taps over USB typed back to back (as
  /// the window's Escape typed them) were noticed 0 times in 6, held 0.15 s 10 in 14, 0.3 s 6 in 8, and 0.4 s 22 in 24.
  /// The analyzer times a press from when it sees it, so 0.4 s stays a tap, short of its long press (0.5 s).
  public static let shortestTouch: TimeInterval = 0.4
  /// The shortest time from a release to the next touch: while a touch is down the analyzer looks for its release every
  /// 20 ms (`touch_wait_release`), and a touch typed right after a release would make two quick clicks one long press.
  public static let shortestGap: TimeInterval = 0.1
  /// How long a sweep's drawing can take, read as it comes, and how long at most a release waits for one a busy Mac
  /// reads late (0.9 to 2.3 s under load).
  static let longestDrawing: TimeInterval = 1.5
  static let longestHold: TimeInterval = 5
  /// Whether a release waits for the drawing under way to end, its touch `held` this long and `behind` bytes of what
  /// came not read yet. A marker or the trigger line picked up is drawn again and again for as long as the touch is
  /// down (firmware `drag_marker`), each time a drawing of its own to `bursts`: waiting for its end, the release never
  /// went, and a tinySA Ultra+ ZS406 stood still with the marker held (1.8.0 to 1.9.0). So with the Mac reading along,
  /// it waits no longer than a sweep's drawing takes.
  static func releaseWaits(held: TimeInterval, behind: Int) -> Bool {
    held < (behind < staleBytes ? longestDrawing : longestHold)
  }
  /// A drawing that has gone on past `Bursts.endlessDrawing` and past twice the screen's pixels in bytes: no sweep's,
  /// but sweeps too fast to tell apart, or a redraw without end. By time alone, a sweep's drawing that a busy Mac read
  /// slowly (0.9 to 2.3 s under load against 0.28 s) was taken for one up to 1.7.
  private func drawingEndless() -> Bool {
    guard bursts.endless() else { return false }
    let screenBytes = (screen?.size).map { $0.width * $0.height * 2 } ?? 480 * 320 * 2
    return burstBytes > 2 * screenBytes
  }

  private func tap(_ kind: String, _ x: Int, _ y: Int) {
    let command = "\(kind) \(x) \(y)"
    lock.locked {
      #if !STORE_EDITION
        if feedTaps {
          // The feeder types them as far apart as the times say: a release dated `shortestTouch` after its touch at
          // least, and a touch `shortestGap` after the release before it.
          var date = Date()
          if kind == "touch", feedTouch == nil {
            if let feedReleasedAt { date = max(date, feedReleasedAt + Self.shortestGap) }
            feedTouchAt = date
          }
          if let feedTouchAt { date = max(date, kind == "release" ? feedTouchAt + Self.shortestTouch : feedTouchAt) }
          FeedTaps.add(command, at: date)
          feedTouch = kind == "touch" ? (x, y) : nil
          if kind == "release" {
            feedTouchAt = nil
            feedReleasedAt = date
          }
        } else {
          taps.append(command)
        }
      #else
        taps.append(command)
      #endif
    }
  }

  /// The span the analyzer sweeps, and with a `target` the span it is set to: the span before and after. Done on the
  /// session's thread with the live screen paused for a moment; `done` is called there. While a program feeds the
  /// pictures, done by borrowing the analyzer from it for a moment. Fails without the analyzer (with the reason).
  public func sweep(_ target: SweepRange?, done: @escaping @Sendable (Result<SweepChange, AnalyzerError>) -> Void) {
    lock.locked { jobs.append((UUID(), .sweep(target, done))) }
  }

  /// Console commands for the analyzer (its markers, say), sent one after another with the live screen paused for a
  /// moment; `done` gets their replies, on the session's thread. While a program feeds the pictures, sent by borrowing
  /// the analyzer from it for a moment. Fails without the analyzer, with the reason.
  public func send(_ commands: [String], done: @escaping @Sendable (Result<[String], AnalyzerError>) -> Void) {
    lock.locked { jobs.append((UUID(), .commands(commands, done))) }
  }

  /// `send`, waiting for the replies (not on the main thread). Commands that haven't started within `timeout` are taken
  /// back, so they never go later unasked (a set-up said to have failed doesn't happen after all); started, they're
  /// waited for.
  public func send(_ commands: [String], timeout: TimeInterval) -> Result<[String], AnalyzerError> {
    let finished = DispatchSemaphore(value: 0)
    let result = LockedValue<Result<[String], AnalyzerError>?>(nil)
    let id = UUID()
    lock.locked {
      jobs.append(
        (
          id,
          .commands(commands) { outcome in
            result.value = outcome
            finished.signal()
          }
        ))
    }
    if finished.wait(timeout: .now() + timeout) == .success, let outcome = result.value { return outcome }
    let takenBack = lock.locked { () -> Bool in
      guard let i = jobs.firstIndex(where: { $0.id == id }) else { return false }
      jobs.remove(at: i)
      return true
    }
    if takenBack { return .failure(.failed("The tinySA was busy for \(Int(timeout)) seconds. Try again.")) }
    _ = finished.wait(timeout: .now() + 30)
    return result.value ?? .failure(.failed("The tinySA didn't answer in time."))
  }

  /// The app's own commands for the analyzer's sweep thread (its held trace's levels read and written: `sweep`, `calc
  /// 2`, `data 1`, `trace 2 value 17 -95.25`), sent together as one sweep's drawing begins over the live screen. The
  /// analyzer runs them after that drawing, one after another, before the next sweep measures anything: none is cut,
  /// the next sweep only waits for them (a few milliseconds each, a `data` read's text more). They aren't a program's
  /// reads: a program reading every sweep gets the next one. Without the live screen (a program's pictures, the
  /// analyzer paused, the live screen off for a program) or with no drawing in time (a keypad open), they fail at once
  /// and nothing is sent: the caller tries again later. `done` gets each line's reply, on the session's thread.
  public func between(_ lines: [String], done: @escaping @Sendable (Result<[String], AnalyzerError>) -> Void) {
    let id = UUID()
    lock.locked {
      ownOnly.insert(id)
      jobs.append((id, .between(lines, unchangedSince: nil) { result, _, _ in done(result) }))
    }
  }

  /// `between`, waiting for the replies (not on the main thread). Taken back if it hasn't started within `timeout`.
  public func between(_ lines: [String], timeout: TimeInterval) -> Result<[String], AnalyzerError> {
    between(lines, timeout: timeout, unchangedSince: nil).result
  }

  /// `between`, and refused, nothing sent, when the work done since `unchangedSince` (`settingsChanges` as a read the
  /// lines were worked out from went) may have changed a setting: a span set, a program's commands, a click on the
  /// picture. Each starts every trace's hold over, so levels read before don't belong in it. The count as they went, and
  /// the number of the drawing they went with (nil if they didn't go): the analyzer ran them after it, and the sweep
  /// after it measures with them in (a read with a later drawing has that sweep's levels).
  public func between(_ lines: [String], timeout: TimeInterval, unchangedSince: Int?)
    -> (result: Result<[String], AnalyzerError>, changes: Int, drawing: Int?)
  {
    let finished = DispatchSemaphore(value: 0)
    let result = LockedValue<(Result<[String], AnalyzerError>, Int, Int?)?>(nil)
    let id = UUID()
    lock.locked {
      ownOnly.insert(id)
      jobs.append(
        (
          id,
          .between(lines, unchangedSince: unchangedSince) { outcome, changes, drawing in
            result.value = (outcome, changes, drawing)
            finished.signal()
          }
        ))
    }
    if finished.wait(timeout: .now() + timeout) == .success, let outcome = result.value { return outcome }
    let takenBack = lock.locked { () -> Bool in
      guard let i = jobs.firstIndex(where: { $0.id == id }) else { return false }
      jobs.remove(at: i)
      return true
    }
    if takenBack { return (.failure(.unavailable("The tinySA was busy for \(Int(timeout)) seconds.")), -1, nil) }
    _ = finished.wait(timeout: .now() + 30)
    return result.value ?? (.failure(.failed("The tinySA didn't answer in time.")), -1, nil)
  }

  /// How many pieces of work that may change a setting (`Job.mayRestartTraces`, clicks on the picture) the session has
  /// done: `between` refuses lines worked out from levels read before one.
  public var settingsChangeCount: Int { lock.locked { settingsChanges } }
  private var settingsChanges = 0

  /// Console commands from another program (`AnalyzerConsole`), sent one after another as the live screen allows,
  /// each with its own time limit, stopping at one the analyzer refuses; waiting for them (not on the main thread). Work
  /// that hasn't started within `timeout` is taken back; started, it's waited for. While a program feeds the pictures,
  /// sent by borrowing the analyzer from it.
  /// `reads`: every line only reads (`calc 2`, `level` alone, whose replies a refusal rule can't tell from a setting's),
  /// so over the live screen they go between sweeps as `data` does; a program's own lines are judged one by one.
  /// `borrows` false: failed rather than sent through a borrow while a program feeds the pictures.
  ///
  /// `givesWay`: the app's own read in the background (the panel's readings), which clicks and values typed for a
  /// keypad never wait behind. Over the live screen it stops before any line not sent yet while one waits, waits a
  /// few seconds at most for a reply, and never goes the paused way: what it didn't read it says by a run with fewer
  /// lines sent, for its caller to ask again later.
  /// `when`: asked on the session's thread just before the first line goes, the live screen paused, with what the
  /// analyzer's screen shows then. False, or that screen not known for sure (the live screen on again a moment ago), and
  /// nothing is sent: a run with no line sent.
  public func console(
    _ lines: [String], timeout: TimeInterval = 30, keepGoing: Bool = false, reads: Bool = false, borrows: Bool = true,
    givesWay: Bool = false, when: (@Sendable (ScreenState) -> Bool)? = nil
  ) -> Result<ConsoleRun, AnalyzerError> {
    let finished = DispatchSemaphore(value: 0)
    let result = ConsoleBox()
    let id = UUID()
    lock.locked {
      if !borrows { ownOnly.insert(id) }
      if givesWay {
        givingWay = givingWay.filter { id in jobs.contains { $0.id == id } }  // none taken back left behind
        givingWay.insert(id)
      }
      jobs.append(
        (
          id,
          .console(lines, keepGoing: keepGoing, reads: reads, when: when) { outcome in
            result.set(outcome)
            finished.signal()
          }
        ))
    }
    if finished.wait(timeout: .now() + timeout) == .success, let outcome = result.get() { return outcome }
    let takenBack = lock.locked { () -> Bool in
      guard let i = jobs.firstIndex(where: { $0.id == id }) else { return false }
      jobs.remove(at: i)
      return true
    }
    if takenBack { return .failure(.failed("The tinySA was busy for \(Int(timeout)) seconds. Try again.")) }
    let longest = lines.map(AnalyzerConsole.timeout(for:)).reduce(0, +) + 10
    _ = finished.wait(timeout: .now() + longest)
    return result.get() ?? .failure(.failed("The tinySA didn't answer in time."))
  }

  /// The analyzer's screen as it is after the work queued before it, waiting for it (not on the main thread): over
  /// USB a capture at that point; from a program feeding pictures, nil (its latest picture is what there is). `atOnce`:
  /// a drawing to send it with waited for a moment and a half at most, then the paused way, a sweep under way perhaps
  /// cut (Escape after a touch). `noDrawing`: the paused way at once, as after a command that put up a screen the tinySA
  /// draws no sweep on (a form, the file browser), where waiting for a drawing only waited.
  public func screenNow(
    timeout: TimeInterval = 30, atOnce: Bool = false, noDrawing: Bool = false
  ) -> Result<Snapshot, AnalyzerError>? {
    if lock.locked({ currentStatus?.feeder != nil }) { return nil }
    let finished = DispatchSemaphore(value: 0)
    let result = SnapshotBox()
    let id = UUID()
    lock.locked {
      jobs.append(
        (
          id,
          .capture(atOnce: atOnce, noDrawing: noDrawing) { outcome in
            result.set(outcome)
            finished.signal()
          }
        ))
    }
    if finished.wait(timeout: .now() + timeout) == .success, let outcome = result.get() { return outcome }
    let takenBack = lock.locked { () -> Bool in
      guard let i = jobs.firstIndex(where: { $0.id == id }) else { return false }
      jobs.remove(at: i)
      return true
    }
    if takenBack { return .failure(.failed("The tinySA was busy for \(Int(timeout)) seconds. Try again.")) }
    _ = finished.wait(timeout: .now() + 10)
    return result.get() ?? .failure(.failed("The tinySA didn't answer in time."))
  }

  /// `sweep`, waiting for the result (not on the main thread: its delegate calls would wait too). A change that hasn't
  /// started within `timeout` (the analyzer busy with a long sweep, say) is taken back, so it never happens later
  /// unasked; one that has started is waited for.
  public func sweep(_ target: SweepRange?, timeout: TimeInterval = 15) -> Result<SweepChange, AnalyzerError> {
    let finished = DispatchSemaphore(value: 0)
    let result = ResultBox()
    let id = UUID()
    lock.locked {
      jobs.append(
        (
          id,
          .sweep(target) { outcome in
            result.set(outcome)
            finished.signal()
          }
        ))
    }
    if finished.wait(timeout: .now() + timeout) == .success, let outcome = result.get() { return outcome }
    let takenBack = lock.locked { () -> Bool in
      guard let i = jobs.firstIndex(where: { $0.id == id }) else { return false }
      jobs.remove(at: i)
      return true
    }
    if takenBack { return .failure(.failed("The tinySA was busy for \(Int(timeout)) seconds. Try again.")) }
    _ = finished.wait(timeout: .now() + 30)
    return result.get() ?? .failure(.failed("The tinySA didn't answer in time."))
  }

  private let lock = NSLock()
  private var jobs: [(id: UUID, job: Job)] = []
  /// Jobs never done through a borrow of the analyzer from a program feeding pictures (`console`'s `borrows`, and every
  /// `between`): the app's own upkeep of the tinySA, which is only the app's while it has the tinySA itself.
  private var ownOnly = Set<UUID>()
  /// In the order they were added: a frame goes to each in turn, the same order every time.
  private var frameHandlers: [(token: UUID, handler: @Sendable (Snapshot, Date) -> Void)] = []
  private var levelsHandlers: [(token: UUID, handler: @Sendable ([Double], Date, SweepRange?, Int) -> Void)] = []
  private var sweepCount = 0
  /// `sweepCount` as the latest `data 2` was heard.
  private var levelsHeardAt: Int?
  /// Each sweep counted (its number, `sweepCount` as it was counted): when its drawing ended (its frame taken from
  /// then on), and those a program's `data 2` read. The latest 2,000, and all from the earliest a recording keeps.
  var sweepEnds: [Int: Date] = [:]  // internal for SweepAccountingTests, which set it before a session starts
  /// The sweeps whose ends recordings running keep (`keepSweepEnds`), from each one's first.
  private var sweepEndsKept: [UUID: Int] = [:]
  var sweepsRead = Set<Int>()  // internal for SweepAccountingTests, which set it before a session starts
  /// The sweeps a `data 2` was sent with, its reply not come yet (it comes once the drawing is over).
  var readsInFlight = Set<Int>()  // internal for SweepAccountingTests, which set it before a session starts
  private var currentStatus: Status?
  private var stopping = false
  private var taps: [String] = []
  /// When the last tap was typed on the analyzer's console.
  private var tapTyped: Date?
  /// Console jobs that give way to clicks (`console`'s `givesWay`), by id; and whether the one running does.
  private var givingWay = Set<UUID>()
  private var givesWayNow = false
  /// Values typed for a number keypad (`enter`), sent once the taps before them are.
  private var typed: [(value: String, done: @Sendable (Bool) -> Void)] = []
  #if !STORE_EDITION
    /// Whether taps go to the feeder: its pictures show, and it passes taps on.
    private var feedTaps = false
    /// A touch given to the feeder and not released yet: released when taps stop going there. When it went down, and when
    /// the release before it went up, as dated for the feeder.
    private var feedTouch: (x: Int, y: Int)?
    private var feedTouchAt: Date?
    private var feedReleasedAt: Date?
  #else
    private var feedTaps: Bool { false }
  #endif
  private let finished = DispatchSemaphore(value: 0)

  // MARK: The session thread's side

  private enum Failure: Error {
    case noAnswer
    case unexpected(String)
    /// The app is quitting, or another program asked for the analyzer: let go now.
    case interrupted
  }

  /// Work for the analyzer itself, done between regions of the live screen.
  private enum Job {
    case sweep(SweepRange?, @Sendable (Result<SweepChange, AnalyzerError>) -> Void)
    case commands([String], @Sendable (Result<[String], AnalyzerError>) -> Void)
    /// Another program's commands (`console`): each its own time limit, stopping at a refusal (or, keeping going,
    /// each refusal noted and the rest sent). Not held back while a keypad is open (a touch on its keys is how a
    /// program closes it): `waitscan` alone is.
    case console(
      [String], keepGoing: Bool, reads: Bool, when: (@Sendable (ScreenState) -> Bool)?,
      @Sendable (Result<ConsoleRun, AnalyzerError>) -> Void)
    /// The analyzer's screen as it is at this point in the work queued before (`capture rle`): `atOnce`, a drawing to
    /// send it with not waited for long (`captureNow`).
    case capture(atOnce: Bool, noDrawing: Bool, @Sendable (Result<Snapshot, AnalyzerError>) -> Void)
    /// The app's own commands for the sweep thread, sent together as a sweep's drawing begins (`between`).
    case between([String], unchangedSince: Int?, @Sendable (Result<[String], AnalyzerError>, Int, Int?) -> Void)

    func fail(_ reason: String) {
      switch self {
      case let .sweep(_, done): done(.failure(.unavailable(reason)))
      case let .commands(_, done): done(.failure(.unavailable(reason)))
      case let .console(_, _, _, _, done): done(.failure(.unavailable(reason)))
      case let .capture(_, _, done): done(.failure(.unavailable(reason)))
      case let .between(_, _, done): done(.failure(.unavailable(reason)), -1, nil)
      }
    }

    /// Whether it may change a setting, which starts every trace's hold over (a span, the sweep's points, a calc): any
    /// but reads (`console` reads, or lines that only read), a capture, the app's own lines for the sweep thread, and
    /// lines that set only what keeps the traces (the reference level, `AnalyzerConsole.keepsTraces`).
    var mayRestartTraces: Bool {
      switch self {
      case .sweep: return true
      case let .commands(lines, _): return !lines.allSatisfy(AnalyzerConsole.keepsTraces)
      case let .console(lines, _, reads, _, _):
        return !reads
          && !lines.allSatisfy {
            AnalyzerConsole.onlyReads($0) || AnalyzerConsole.waitsForSweeps($0) || AnalyzerConsole.keepsTraces($0)
          }
      case .capture, .between: return false
      }
    }

    /// Done with a keypad open too: other programs' commands, and captures.
    var isConsole: Bool {
      switch self {
      case .console, .capture: return true
      case .sweep, .commands, .between: return false
      }
    }
  }

  private enum Mode {
    /// The firmware's live screen (`refresh on`): every region as it is drawn.
    case stream
    /// A capture after every sweep (`waitscan 1`, `capture rle`), for firmware without the live screen.
    case poll
    /// No live screen: commands go straight to the console, and a picture is a capture taken now and then
    /// (`pictureEvery`). When no picture is wanted live (`live` off: the command line sending commands), and while a
    /// program has paused the analyzer, which then redraws its graph without end and would leave the live screen no
    /// quiet moment for a command.
    case quiet
  }

  private static let prompt = Array("ch> ".utf8)
  private var port: SerialPort?
  private var instrument = Instrument.tinySA
  private var screen: Framebuffer?
  private var stream: ScreenStream?
  private var mode = Mode.stream
  private var wantsLive = true
  private var keeping = false
  /// With the live screen off: a picture after each sweep a program runs unless told otherwise, taken as its sweep
  /// ends (the analyzer paused then: nothing to cut). One every so many seconds, while the analyzer sweeps, breaks off
  /// the sweep under way (with no live screen, a sweep's end can't be waited for): only when a program asks for it.
  private var quietPictures: (sweeps: Int, seconds: TimeInterval) = (1, 0)
  private var pictureCost: TimeInterval?
  /// Sweeps a program has run since the last picture.
  private var sweepsSincePicture = 0
  /// A program sent `pause` (and not `resume` since): the analyzer sweeps only when a program asks.
  private var analyzerPaused = false
  /// Whether a program left the analyzer paused (`pause` sent, no `resume` since).
  public var paused: Bool { lock.locked { analyzerPaused } }
  /// The sweeps the live screen shows, for programs' commands sent between them (`runConsoleLive`), and where the graph
  /// begins: regions left of it (the status column's battery and clock) aren't sweeps.
  private var bursts = Bursts()
  private var graphLeft = 0
  /// The graph's left edge as last found on this connection's screen (nil until it is).
  private var graphLeftFound: Int?
  /// The sweep (`bursts.count` then) a program's `data` read last: the next waits for a newer one, so no sweep is read
  /// twice, nor counted twice.
  private var lastReadSweep = -1
  /// A command's reply being read from the live screen's text, and the reply once it's whole.
  private var liveReply: LiveReply?
  private var liveAnswer: String?
  /// A command for the analyzer's sweep thread waiting to go the moment a sweep's drawing begins, one after `after`:
  /// sent from the parsing itself, at that drawing's first region (`draw`), while the drawing goes on, so it runs
  /// between that sweep and the next, cutting neither. Then the sweep it went with: its number, when it began (the
  /// drawing before ended) and ended (its own drawing began).
  private var sendAtDrawing: (line: String, after: Int)?
  private var sentWith: (sweep: Int, began: Date?, ended: Date?)?
  /// The latest drawing begun at the graph's first cell, where a sweep's drawing begins, as `sentWith` has a sweep; and
  /// that drawing as the reply of a command for the sweep thread came whole. The analyzer runs one once the drawing
  /// under way as it came is over, and answers then: a reply after a later sweep's drawing began than the one it was
  /// sent with went with that later one (the session read the drawing it was sent with from what the Mac's USB driver
  /// kept, the drawing over already, and more of it kept than it saw).
  private var drawingOpened: (sweep: Int, began: Date?, ended: Date?)?
  private var answeredAfter: (sweep: Int, began: Date?, ended: Date?)?
  /// When the sweep under way as the live screen was last started began: as the whole capture just before `refresh
  /// on` ended. The analyzer runs a capture in its sweep thread, breaking off the sweep it was making, and sweeps
  /// afresh once the capture is sent (measured: the first drawing came 0.57 s after `refresh on`, a whole sweep's
  /// measuring). A sweep with no drawing seen before it began then.
  private var streamStartedAt: Date?
  /// When the latest capture's last byte came.
  private var captureEnded: Date?
  /// When the analyzer last started a sweep afresh as a command of the sweep thread ended (a resume, a read the paused
  /// way, a setting): the sweep under way as the live screen comes on began then, if no capture came since.
  private var sweepRestartedAt: Date?
  /// A capture waiting to go as a drawing after `after` begins, as reads go: it runs after that drawing, before the
  /// next sweep measures anything, so it cuts no sweep (one sent while a sweep is measured breaks it off, its first
  /// points already in the traces, a max hold's among them). Whether the latest one armed has come.
  private var captures = LiveCaptures()
  /// How long a sweep took, as last learned (kept as the live screen starts over, its drawings learned afresh).
  private var knownSweepTime: TimeInterval?
  /// How long a sweep measures, from one drawing's end to the next's start, as the latest four say (kept as the live
  /// screen starts over, learned afresh after a setting that may change it): a drawing that begins sooner after the
  /// sweep under way began isn't that sweep's.
  private var measureGaps: [TimeInterval] = []
  private var knownMeasure: TimeInterval? {
    guard !measureGaps.isEmpty else { return nil }
    let sorted = measureGaps.sorted()
    return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
  }
  /// Whether `streamStartedAt` is when the sweep under way began for sure (a capture or a sweep-thread command just
  /// ended), not only when the live screen came on.
  private var sweepStartKnown = false
  /// When `refresh on` was last written: a drawing whose regions come at once after it was under way already.
  private var refreshOnAt: Date?
  /// When the sweep under way then began, as last known: the end of the last drawing seen, a capture's, or the last
  /// command's that starts a sweep over.
  private var sweepBeganBeforeOn: Date?
  /// The first drawing after the live screen started, while it isn't known to be a sweep's own whole drawing: no read
  /// goes with it. It may be the tail of a drawing under way, or what the analyzer redraws as it resumes (its waterfall,
  /// 25 to 36 KB measured when `refresh on` came during it): a read sent with one of those went before any new
  /// sweep, or cut the next. (The bit it redraws as the live screen comes on, 88 bytes 30 ms after `refresh on`, isn't a
  /// drawing at all: a region of under 64 pixels doesn't begin the first.) Taken for a sweep's own (nil) when it begins
  /// most of a sweep's measuring after the sweep under way began for sure (the first sweep after `menu 1`, measured
  /// 0.75 to 0.86 s after it, a sweep 0.6 s). Otherwise counted as a sweep, and its end taken for the next sweep's
  /// start, only when it's as big as a sweep's drawing; one begun too soon for a sweep is never counted, the next sweep
  /// measured after it.
  private var partialBurst: Int?
  /// The live screen's first drawing (its number), and what it was: begun too soon after the sweep under way began to
  /// be a sweep's (the analyzer's redraw as it resumes, the next sweep measured after it), or a sweep's own and when
  /// that sweep began.
  private var firstDrawing = 1
  private var firstTooSoon = false
  private var firstSweepBegan: Date?
  /// When the sweep now drawn began (its measuring), as worked out as its drawing began: a read sent while it's drawn
  /// gets that sweep's times.
  private var drawingSweepBegan: Date?
  /// The live screen's first sweep since it came back (its drawing's number): a read asked while its drawing is under
  /// way still goes with it (`sendDuringDrawing`). Nil while it isn't known which drawing that is.
  private var firstSweep: Int?
  /// The latest drawing known to be over (its number): a reply from the sweep thread, or a capture, came after it
  /// began, and the analyzer sends those only once a drawing is done.
  private var drawingOver = 0
  /// Whether the first sweep's drawing was under way as the live screen came back (only its rest seen, its start not),
  /// and how big that drawing was the last time it was seen whole: after a resume the analyzer draws all of its graph
  /// (287 KB on a tinySA Ultra+, against 167 KB for a sweep).
  private var firstSweepTail = false
  private var firstSweepBytes: Int?
  /// Bytes a second the analyzer sends while it draws, as the latest four drawings of 20 KB or more say.
  private var drawingRates: [Double] = []
  /// When the latest region of the graph came, as worked out (`cameAt`): the next one came no sooner.
  private var lastRegionAt: Date?
  /// Which sweep each drawing of the live screen's run is (its number among those counted), and the drawings known
  /// over so far.
  private var drawingSweeps: [Int: Int] = [:]
  private var drawingsEnded = 0
  /// Whether the drawing under way paused inside (opened again): its time says nothing of the rate the analyzer sends.
  private var drawingPaused = false
  /// Whether the drawing under way was read with more than `fellBehindBytes` of the stream waiting behind a region of
  /// it: its times as parsed, and its rate, aren't the analyzer's.
  private var drawingFellBehind = false
  static let fellBehindBytes = 16 << 10
  /// When the reading thread's latest read of the stream ended (`readStream`), how long it was away before it (not
  /// reading past the read's own wait: held up by a busy Mac, App Nap or a stop, or at its own work), and the latest
  /// while it was away a while (`Bursts.gap` or more), from when to when. What the analyzer drew meanwhile the Mac's USB
  /// driver kept, and it may hand that on more slowly than the session reads: less waits than came (`unseen`).
  private var streamReadAt: Date?
  private var awayBeforeRead: TimeInterval = 0
  private var lastAway: (from: Date, to: Date)?

  /// Bytes the analyzer may have drawn, unseen, of a drawing it could begin from `earliest` on: what it sends at its
  /// rate (1 MB a second before that's known) for as long as the reading thread was last away after then. None when
  /// that was over before: a pause while the analyzer measured hid nothing.
  private func unseen(after earliest: Date) -> Int {
    guard let away = lastAway, away.to > earliest else { return 0 }
    return Int(min(away.to.timeIntervalSince(max(away.from, earliest)), 10) * (drawingRate ?? 1_000_000))
  }

  /// The soonest the drawing under way (or the next) could have begun: once the drawing before it ended and most of a
  /// measuring went by; any time, before either is known.
  private var drawingEarliest: Date {
    (bursts.last?.end ?? .distantPast).addingTimeInterval(0.8 * (knownMeasure ?? 0))
  }
  private var drawingRate: Double? {
    guard !drawingRates.isEmpty else { return nil }
    let sorted = drawingRates.sorted()
    return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
  }
  /// When the live screen was last turned off: drawings' sizes are kept over a short while off (a holder's quiet
  /// bracket), learned afresh after a longer one.
  private var streamOffAt: Date?
  /// Bytes of the smallest drawing taken for a sweep's: a sweep redraws its trace's part of the graph (167 KB with the
  /// waterfall on a tinySA Ultra+), far more than the bit the analyzer redraws as the live screen comes on.
  static let sweepDrawingBytes = 1_000
  /// Before a few drawings have been seen: bytes behind a drawing's first region past which it may be over.
  static let staleBytes = 16 << 10
  #if DEBUG
    /// Checks with the stand-in analyzer, whose pseudo-terminal holds only 1 KB: bytes read with a drawing's first
    /// region and behind it past which it's taken for too late (scripts/standin-analyzer.py --stale-every).
    static let staleBytesForTests = ProcessInfo.processInfo.environment["TINYSA_SCREEN_STALE_BYTES"].flatMap(Int.init)
  #endif
  private var chunkBytes = 0
  /// The graph regions' bytes of the drawing under way, and of the latest drawings (much the same size each sweep:
  /// the trace, a waterfall's scroll): how much of a drawing is still to come when a read is due to go with it.
  private var burstBytes = 0
  private var burstSizes: [Int] = []
  /// A drawing taken for too late to send a read with, logged once a job.
  private var lateLogged = false
  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "live console")
  private var lastPicture = Date.distantPast
  /// Live wanted now: asked for, and the analyzer not paused by a program, nor its holder having asked for quiet.
  private var liveNow: Bool { lock.locked { wantsLive && !quietAsked } && !analyzerPaused }
  private var quietAsked = false

  /// The holder asked for the live screen off (`picture` live false): pictures by the rate instead, recordings too.
  public var quiet: Bool {
    get { lock.locked { quietAsked } }
    set { lock.locked { quietAsked = newValue } }
  }
  /// Bytes read and not yet used (replies before the live screen starts).
  private var pending: [UInt8] = []
  private var dirty = false
  private var lastFrame = Date.distantPast
  private var lastChecks = Date.distantPast
  #if !STORE_EDITION
    private var feedPicture: Date?
    /// The usual time between a feeder's pictures: a picture is stale after three of them (and at least 6 s), so a feeder
    /// with slow sweeps isn't shown as stopped between pictures.
    private var feedInterval: TimeInterval = 0
    /// Whether the feeder's latest picture, live when it came, shows the analyzer's keypad. The analyzer doesn't sweep
    /// while its keypad is open and draws nothing until a key is pressed, so no picture comes and the last one is still
    /// what it shows: never stale.
    private var feedKeypad = false
  #endif
  private var deviceSource = ""
  private var lastStatus: Status?
  /// Regions of the live screen skipped so far (damaged by a command's echo), and when that was last looked at.
  private var skippedSeen = 0
  private var lastSkipCheck = Date.distantPast
  private var lastTap = Date.distantPast
  /// Where a touch went down that hasn't been released yet: the analyzer waits for the release, with its sweep stopped,
  /// so it is always sent before letting go. And when it went down, and when the release before it went up: a release
  /// goes out `shortestTouch` after its touch at least, and a touch `shortestGap` after the release before it.
  private var touchHeld: (x: Int, y: Int)?
  private var touchedAt: Date?
  private var releasedAt: Date?
  /// When the copy last held all the analyzer had sent: a read of the live screen that found nothing more coming, a
  /// tenth of a second (`Bursts.gap`) after its last bytes, or a whole capture asked. A value typed after a tap waits
  /// for one (`sendTyped`).
  private var copiedAt: Date?
  /// When the live screen last brought bytes: a stream that has gone quiet is checked (a Mac that slept turns it off).
  private var lastData = Date.distantPast
  #if !STORE_EDITION
    /// The last feeder seen, and when: a moment's unreadable state.json doesn't end its turn.
    private var lastFeeder: (state: FeedState, seen: Date)?
    /// When tinySA Screen asked the feeder for the analyzer (`OwnBorrow`), for work waiting (a span, markers); nil when
    /// it hasn't. Whether the work has been done since, and until when the analyzer's screen shows here after it, so the
    /// window shows what it did before the feeder takes the analyzer back.
    private var borrowAsked: Date?
    /// The ports of the tinySA Ultras another program had open as the analyzer was asked of its feeder: the one it has,
    /// opened when it lends it (not another analyzer on USB).
    private var borrowPorts: Set<String> = []
    private var borrowRan = false
    private var borrowShowUntil = Date.distantPast
    /// Since when work has waited for another program's request to go before this app asks.
    private var queuedAt: Date?
    /// What the feeder last said it did with the analyzer's markers (`FeedState.markers`).
    private var feedMarkers: String?
    /// When this app's last borrow ended.
    private var borrowEnded = Date.distantPast
    /// The process of a feeder that was asked for the analyzer and didn't lend it: not borrowable while it feeds, for a
    /// minute (it may lend once it's restarted on newer code); and the processes seen lending it to this app.
    private var notLending: Int32?
    private var notLendingSince = Date.distantPast
    private var lenders: Set<Int32> = []
    /// Processes that were asked for the analyzer, didn't lend it and haven't been seen lending since.
    private var refused: Set<Int32> = []
    /// How long a feeder may take to lend the analyzer, and to have it back from tinySA Screen at the latest.
    static let lendWait: TimeInterval = 10
    static let borrowLimit: TimeInterval = 30
    /// Whether a tinySA Ultra is on USB (a feeder's analyzer can have its span set), and when that was last looked at.
    private var ultraOnUSB = false
    private var ultraChecked = Date.distantPast
  #else
    // Nothing is borrowed here: no program feeds the pictures, and none is lent the analyzer.
    private var borrowAsked: Date? { nil }
    private var borrowPorts: Set<String> { [] }
    private func endBorrow() {}
  #endif
  private var lastYieldCheck = Date.distantPast
  private var yieldAsked = false
  /// When `refresh on` went out to a quiet stream, until its echo comes back; and the latest text between regions.
  private var probeSent: Date?
  private var recentText = ""
  /// The screen changed and isn't in a frame yet: since when, and when last. A sweep is drawn in a burst of regions a
  /// few milliseconds apart, then nothing until the next sweep, so a frame is taken once the regions pause.
  private var frameDue: Date?
  private var lastChange = Date.distantPast

  private var isStopping: Bool { lock.locked { stopping } }
  /// The session is letting go of the analyzer (`letGo`): waits aren't broken off for a quit or a lend meanwhile.
  private var lettingGo = false

  private func run() {
    #if !STORE_EDITION
      FeedTaps.startOver()  // taps clicked before this run are no one's to type
      // A feeder is told every second that someone watches, on a timer of its own: a turn held up (a long command, a
      // busy Mac) made the mark over 3 s old, and the feeder took the window for closed and stopped its pictures.
      let watchingQueue = DispatchQueue(label: "io.github.tolgabalci.tinysa-screen.watching", qos: .utility)
      let watching = DispatchSource.makeTimerSource(queue: watchingQueue)
      watching.schedule(deadline: .now(), repeating: 1)
      watching.setEventHandler { FeedState.touchWatching() }
      watching.resume()
    #endif
    // Each turn in a pool of its own: this thread runs as long as the app, and what Foundation lends a turn (frames
    // packed, text read off the screen, files written) is let go of at its end rather than piling up for hours.
    while !isStopping { autoreleasepool { turn() } }
    failJobs("\(Edition.name) is quitting.")
    #if !STORE_EDITION
      passTaps(false)
    #endif
    letGo()
    #if !STORE_EDITION
      endBorrow()
      watching.cancel()
      watchingQueue.sync {}  // a touch under way done first: none comes after
      FeedState.stopWatching()
    #endif
    finished.signal()
  }

  /// One turn of the session's loop: a feeding program or a borrower looked at, then the analyzer connected, or its
  /// screen and jobs seen to (`pump`).
  private func turn() {
    #if !STORE_EDITION
      let now = Date()
      // A feeding program comes first (unless it has lent the analyzer to this app), then one that asked to borrow
      // the analyzer.
      if port == nil || now.timeIntervalSince(lastChecks) >= 0.25 {
        lastChecks = now
        let current = FeedState.current()
        if let current { lastFeeder = (current, now) }
        let feed = current ?? recentFeeder(now)
        if let current { noteClicksDropped(by: current) }
        // Seen lending to this app: one that lends, even if it takes the analyzer back before it's next looked at.
        if let feed, lentToUs(feed), let pid = feed.pid {
          lenders.insert(pid)
          refused.remove(pid)
        }
        if let feed, !lentToUs(feed) {
          letGo()
          borrow(from: feed, now: now)
          let passing = feed.state == "holding" && feed.taps == true
          passTaps(passing)
          lock.locked { taps.removeAll() }  // clicked as the feeder came: never typed later, on a port
          dropTyped()
          showFeed(feed, taps: passing)
          // Ten times a second: a feeder may put two pictures a moment apart (a sweep's, then the same screen with
          // PAUSED), and each is a frame.
          pause(0.1)
          return
        }
        passTaps(false)
        if feed == nil {
          // No feeder (it stopped, even while lending): the analyzer is this app's again, borrowed or not.
          if borrowAsked != nil { endBorrow() }
          lastFeeder = nil
          feedPicture = nil
          feedInterval = 0
          feedKeypad = false
        } else if let asked = borrowAsked, now.timeIntervalSince(asked) > Self.borrowLimit {
          letGo()
          endBorrow()
          failJobs("The tinySA was borrowed for too long. Try again.")
          return
        }
        if !keepsAnalyzer, let request = BorrowRequest.current() {
          letGo()
          failJobs("\(request.name) is using the tinySA.")
          publish(
            Status(
              source: deviceSource,
              note: "\(request.name) is using the tinySA. Its screen appears here when that program is done.",
              why: "lent", controllable: false))
          pause(0.5)
          return
        }
      }
    #endif
    if port == nil {
      #if !STORE_EDITION
        if borrowAsked != nil, borrowRan || lock.locked({ jobs.isEmpty }) {
          endBorrow()  // its work done, failed or taken back: nothing to borrow the analyzer for
          return
        }
      #endif
      if borrowAsked == nil { failJobs(lastStatus?.note ?? Status.notFound) }
      connect()
    } else {
      pump()
      #if !STORE_EDITION
        // Borrowed for work that's done, and its screen shown here a moment (or the work was taken back while this
        // connected): back to the feeder.
        if borrowAsked != nil, lock.locked({ jobs.isEmpty }), !borrowRan || Date() >= borrowShowUntil {
          letGo()
          endBorrow()
        }
      #endif
    }
  }

  #if !STORE_EDITION
    /// The clicks a feeder said it left out, too old to type, by its process: the window says so as the count grows.
    private var clicksDropped: (pid: Int32?, count: Int) = (nil, 0)

    private func noteClicksDropped(by feed: FeedState) {
      let count = feed.tapsDropped ?? 0
      let before = clicksDropped.pid == feed.pid ? clicksDropped.count : 0
      clicksDropped = (feed.pid, count)
      guard count > before else { return }
      Self.log.notice("\(feed.name ?? "the feeder", privacy: .public) left out \(count - before) clicks, too old to type")
      onClicksDropped?(feed.name ?? "The program showing the tinySA")
    }

    /// Clicks a feeding program left out, too old to type on the analyzer: its name. Called from the session's thread.
    public var onClicksDropped: (@Sendable (String) -> Void)? {
      get { lock.locked { clicksDroppedHandler } }
      set { lock.locked { clicksDroppedHandler = newValue } }
    }
    private var clicksDroppedHandler: (@Sendable (String) -> Void)?

    /// The feeder seen within the last 1.5 s, while its state.json can't be read (a feeder writing it in place).
    private func recentFeeder(_ now: Date) -> FeedState? {
      guard let lastFeeder, now.timeIntervalSince(lastFeeder.seen) < 1.5,
        FileManager.default.fileExists(atPath: Integration.stateFile.path)
      else { return nil }
      return lastFeeder.state
    }
  #endif

  private func connect() {
    let found = devices()
    // Borrowed: the analyzer the feeder lent, its port the one it had open as it was asked; with more than one tinySA
    // on USB and that not known, none rather than another one.
    let tinySAs = found.filter { $0.instrument == .tinySA }
    let ultras = tinySAs.filter(Self.isUltra)
    let lent = borrowPorts.isEmpty ? (tinySAs.count == 1 ? ultras.first : nil) : ultras.first { borrowPorts.contains($0.path) }
    guard let device = borrowAsked != nil ? lent : found.first else {
      #if !STORE_EDITION
        if borrowAsked != nil {
          endBorrow()  // lent by its feeder, but gone: given back at once, before the work hears why
          failJobs(
            borrowPorts.isEmpty && tinySAs.count > 1 && !ultras.isEmpty
              ? "More than one tinySA is connected, and \(Edition.name) can't tell which one \(lastFeeder?.state.name ?? "the feeding program") uses. Make the change in that program."
              : "The tinySA isn't connected to this Mac.")
          return
        }
      #endif
      publish(
        Status(
          source: "", note: Status.notFound, why: "usb",
          controllable: false))
      pause(1)
      return
    }
    guard let users = whoHas(device.path) else {
      // Who has the port isn't known (lsof hung, or the session stops): never opened then, since a program that
      // opened it without exclusive access doesn't refuse another open. Asked again in a moment.
      pause(1)
      return
    }
    if !users.isEmpty, borrowAsked != nil {
      pause(0.2)  // the feeder lending the analyzer is still letting go of it
      return
    }
    if !users.isEmpty {
      publish(inUse(by: users.joined(separator: ", ")))
      pause(2)
      return
    }
    do {
      port = try SerialPort(path: device.path)
      holdingAnalyzer(true)
      instrument = device.instrument
      graphLeftFound = nil  // this connection's screen: its grid found afresh
      sweepsOnUnknown = 0
      copyStale = false
      yieldAsked = false
      try greet()
      let version = try command("version").split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
      var model = try command("info").split(whereSeparator: \.isNewline).first.map(String.init) ?? device.product
      if model.hasPrefix("Board: ") { model = String(model.dropFirst("Board: ".count)) }  // a NanoVNA's info
      let size = instrument == .tinySA ? ScreenSize.of(version: version) : ScreenSize.of(nanoVNA: device.product)
      let screen = Framebuffer(size: size)
      try Capture.apply(capture(size), to: screen)
      copyStaleUntil = nil  // the copy whole again
      self.screen = screen
      deviceSource = [model, Self.shortVersion(version)].filter { !$0.isEmpty }.joined(separator: " · ")
      let facts = Analyzer(model: model, firmware: Self.shortVersion(version), port: device.path)
      lock.locked {
        connected = facts
        lastSpan = nil
      }
      floorMoves(for: Self.floorSettlesAfterConnecting)
      analyzerPaused = false
      streamWorks = nil  // this connection's firmware: the live screen looked for afresh
      streamOff = false
      resumeAt = nil
      if liveNow {
        mode = try startStream() ? .stream : .poll
      } else {
        mode = .quiet
        lastPicture = Date()  // the capture just taken
      }
      publishFrame()
      // Told before the first frame goes to the frame handlers, which judge it with the status it came with (the
      // window's check for the analyzer's markers, say: not with "lent to another program" from before).
      publish(
        Status(
          source: deviceSource, note: nil, controllable: true, tunable: instrument == .tinySA && size == .ultra,
          instrument: instrument))
      recordFrame()
    } catch Failure.interrupted {
      letGo()
    } catch SerialPort.Failure.busy {
      dropPort()
      if borrowAsked != nil {
        pause(0.2)
        return
      }
      publish(inUse(by: nil))
      pause(2)
    } catch {
      dropPort()
      if borrowAsked != nil {
        endBorrow()  // lent by its feeder: given back at once (before the work hears why), not tried for long
        failJobs("The tinySA didn't answer over USB.")
        return
      }
      publish(
        Status(
          source: device.product,
          note: "The tinySA doesn't answer over USB. Switch it off and on, or plug its cable in again.",
          why: "not-answering", controllable: false))
      pause(2)
    }
  }

  /// Who has a port, as `portUsers` answers, waited for however long it takes (lsof on a busy Mac can take over 10 s).
  /// Past `portUsersNote` seconds the window says the session is checking. Nil when it isn't known (lsof hung and was
  /// stopped) or the session stops meanwhile.
  private func whoHas(_ path: String) -> [String]? {
    let check = portUsers
    let answer = LockedValue<[String]??>(.none)
    let answered = DispatchSemaphore(value: 0)
    DispatchQueue.global(qos: .userInitiated).async {
      let users = check(path)
      answer.locked { answer.value = .some(users) }
      answered.signal()
    }
    let noteAt = Date() + portUsersNote
    var noted = false
    while answered.wait(timeout: .now() + 0.05) == .timedOut {
      if isStopping { return nil }
      if !noted, Date() >= noteAt, borrowAsked == nil {
        noted = true
        publish(Status(source: "", note: "Checking whether another program is using the tinySA…", controllable: false))
      }
    }
    return answer.locked { answer.value } ?? nil
  }

  private func inUse(by names: String?) -> Status {
    let who = names ?? "another program"
    return Status(
      source: "", note: "The tinySA is in use by \(who). Its screen appears here when that program is done.",
      why: "in-use", controllable: false)
  }

  /// "v1.4-252" from "tinySA4_v1.4-252-g2b4aa51"; "v1.2.52" from a NanoVNA's "1.2.52".
  static func shortVersion(_ version: String) -> String {
    if let first = version.first, first.isNumber { return "v" + version }
    guard let v = version.range(of: "_v") else { return version }
    let rest = version[v.upperBound...]
    let parts = rest.split(separator: "-")
    return "v" + parts.prefix(2).joined(separator: "-")
  }

  /// The live screen and the taps, or a sweep and a capture, until something goes wrong.
  private func pump() {
    guard let port, let screen else { return }
    do {
      try sendTaps()
      try sendTyped(screen)
      // A band waits while a keypad is open on the analyzer: its `sweep` would wait for a sweep, the console with it.
      if touchHeld == nil, lock.locked({ taps.isEmpty && !jobs.isEmpty }) {
        let keypad = try waits(on: screen)
        if keypad, borrowAsked == nil, lock.locked({ jobs.contains { $0.job.isConsole } }) {
          try runJobs(keypadOpen: true)  // other programs' commands only: the rest wait for the keypad to close
        } else if !keypad {
          try runJobs()
          #if !STORE_EDITION
            if borrowAsked != nil {
              borrowRan = true
              borrowShowUntil = Date() + 1.2  // a sweep or two drawn after it, here, before the feeder has it back
            }
          #endif
        }
        #if !STORE_EDITION
          if keypad, borrowAsked != nil {
            // Borrowed with a keypad open (the feeder couldn't cancel it): the analyzer refuses a span until it closes.
            letGo()
            endBorrow()  // given back first, so the work's failure finds the analyzer the feeder's again
            let hint = lastFeeder?.state.taps == true ? " or with Escape in the window" : ""
            failJobs("A keypad is open on the tinySA. Close it on the tinySA\(hint), then try again.")
            return
          }
        #endif
      }
      // The live screen back on after a job, no other having come meanwhile.
      if mode == .stream, streamOff, let resumeAt, Date() >= resumeAt, lock.locked({ jobs.isEmpty }) {
        try resumeStream()
      }
      // Live wanted again (a request needing pictures, the analyzer resumed), or not any more.
      if mode == .quiet, liveNow {
        try goLive()
      } else if mode == .stream, !liveNow {
        try pauseStream()
        mode = .quiet
        streamOff = false
        resumeAt = nil
      }
      switch mode {
      case .quiet:
        try waitWithoutReading(0.02)
      case .stream:
        let watch = GapWatch()
        let bytes = try readStream(port, timeout: 0.03)
        watch.read(bytes.count, drawing: bursts.drawing)
        if !bytes.isEmpty {
          lastData = Date()
          draw(bytes)
        } else if !streamOff, let read = streamReadAt, read.timeIntervalSince(lastData) >= Bursts.gap {
          copiedAt = read  // nothing more on its way: the copy holds all the analyzer drew
        }
        watch.parsed()
        bursts.tick(Date())
        drawingEndedNoted()
        try checkStream()
      case .poll:
        if instrument == .tinySA, touchHeld == nil, !ScreenState.of(screen.snapshot()).isKeypad {
          _ = try command("waitscan 1", timeout: 30)
        } else {
          // A NanoVNA has no waitscan, and a tinySA doesn't sweep while a touch is down or its keypad is open (a
          // waitscan then would hold the console until the keypad closes): a picture every half second.
          try waitWithoutReading(0.5)
        }
        try Capture.apply(capture(screen.size), to: screen)
        copyStaleUntil = nil  // the copy whole again
        dirty = true
        recordFrame()
      }
      if dirty, Date().timeIntervalSince(lastFrame) >= 1.0 / 25 { publishFrame() }
      recordFrameWhenDrawn()
    } catch Failure.interrupted {
      letGo()
      if borrowAsked != nil { endBorrow() }
    } catch {
      Self.log.error("the analyzer dropped and found again: \(String(describing: error), privacy: .public)")
      dropPort()
      if borrowAsked != nil {
        // Borrowed: the work failed (and was told so); the analyzer goes back to the feeder at once.
        endBorrow()
        return
      }
      publish(
        Status(
          source: "", note: Status.disconnected, why: "usb",
          controllable: false))
      pause(1)
    }
  }

  private func draw<Bytes: Sequence>(_ bytes: Bytes) where Bytes.Element == UInt8 {
    guard let screen else { return }
    chunkBytes = bytes.underestimatedCount
    stream?.feed(bytes) { event, unparsed in
      if case let .text(text) = event {
        // A program's command sent over the live screen: its reply.
        if var reply = liveReply, liveAnswer == nil {
          liveAnswer = reply.add(text)
          liveReply = reply
          // (Several lines sent together: by the first, all of them the sweep thread's.)
          if liveAnswer != nil,
            AnalyzerConsole.runsInTheSweepThread(reply.command.components(separatedBy: "\r")[0])
          {
            drawingOver = bursts.started
            answeredAfter = drawingOpened
          }
        }
        // The echo of a `refresh on` sent to a quiet stream: the console answers.
        recentText = String((recentText + text).suffix(64))
        if probeSent != nil, recentText.contains("refresh on") {
          probeSent = nil
          recentText = ""
        }
        return
      }
      switch event {
      case let .fill(x, _, width, _, _), let .bulk(x, _, width, _, _):
        // The graph's: a sweep drawn. Not the few pixels the analyzer redraws as the live screen comes on (88 bytes, 30
        // ms after `refresh on`): the live screen's first drawing begins with a region of the graph's cells.
        if x + width > graphLeft, bursts.started >= firstDrawing || Self.pixels(event) >= 64 {
          let (ended, before) = (bursts.last, bursts.started)
          let now = max(cameAt(behind: unparsed), lastRegionAt ?? .distantPast)
          // After a pause too short for a sweep to have been measured since the region before (most of a measuring),
          // a region that isn't the graph's first cell, where a sweep's drawing begins, is that drawing's still: the
          // Mac held up reading (busy), and the analyzer waited on USB meanwhile. Seen once as two drawings, it would
          // count a sweep that isn't one, and send what's due with it while the drawing may be all but over.
          // A longer pause: the drawing's still if it's well short of a whole one (three quarters, the first sweep
          // after the live screen came back against its own whole size: after a resume it's all of the graph).
          let pause = lastRegionAt.map { now.timeIntervalSince($0) } ?? .infinity
          let whole = bursts.started == firstSweep ? firstSweepBytes ?? typicalDrawing : typicalDrawing
          let unfinished = bursts.started > 0 && whole.map { burstBytes < $0 * 3 / 4 } == true
          let opens = opensDrawing(event)
          let wasDrawing = bursts.drawing
          let continuing = Self.continuesDrawing(
            pause: pause, opens: opens, measure: knownMeasure, unfinished: unfinished)
          lastRegionAt = now
          // At the graph's first cell a sweep's drawing begins, a pause before it or not (`Bursts.region`).
          bursts.region(at: now, continuing: continuing, opens: opens)
          // A drawing read with more of the stream already waiting behind it than a moment's (the Mac held up, its USB
          // driver keeping what came meanwhile): its times as parsed aren't when it came, nor its rate the analyzer's.
          let behind = unparsed + (port?.waiting() ?? 0)
          // So too one the analyzer may have drawn while the reading thread was away (`unseen`).
          let unseenOfIt = unseen(after: drawingEarliest)
          if behind > Self.fellBehindBytes || unseenOfIt > 0 { drawingFellBehind = true }
          // A drawing begun away from the graph's first cell, where a sweep's begins: said, with why it isn't the one
          // before's still (the first drawing after the live screen came on aside).
          if bursts.started > before, !opens, before != partialBurst, bursts.started != partialBurst {
            Self.log.notice(
              "a drawing begun away from the graph's first cell, \(pause, format: .fixed(precision: 3)) s after the one before's last region, \(behind) bytes behind; the one before \(self.burstBytes) bytes, a measuring \(self.knownMeasure ?? -1, format: .fixed(precision: 3)) s"
            )
          }
          // Paused inside: a pause of 0.1 s or more as parsed, or the drawing closed a moment ago by the time going by
          // (the Mac held up after the parse before, the rest read from its USB driver's backlog).
          if continuing, bursts.started == before, pause >= Bursts.gap || !wasDrawing {
            drawingPaused = true
            Self.log.notice("a pause of \(pause, format: .fixed(precision: 3)) s inside a drawing: the same drawing")
          }
          drawingEndedNoted()
          // The drawing before this one the live screen's first, too small for a sweep's: not a sweep's end.
          var afterRedraw = false
          // Begun right after the drawing before, as read (the two read back to back from what the Mac kept): that one
          // ended a measuring before this one began, whatever its last region's time as parsed says.
          var backToBack = false
          if bursts.started > before, let measure = knownMeasure, let last = bursts.last,
            Self.readBackToBack(gap: now.timeIntervalSince(last.end), measure: measure, behind: behind)
          {
            backToBack = true
            let ended = now.addingTimeInterval(-measure)
            if let sweep = drawingSweeps[before] {
              lock.locked { sweepEnds[sweep] = min(sweepEnds[sweep] ?? ended, ended) }
            }
          }
          if bursts.started > before {
            // The drawing before is whole on the copy, this one not applied yet: its picture taken now if the pause
            // after it wasn't seen (the Mac held up, two sweeps' drawings read in one go), so each sweep has its own
            // and the peak hold sees every one. Up to 1.7 the two shared a picture and a burst in the first got no
            // label.
            if frameDue != nil {
              recordFrame(ofDrawing: before, endedAt: pause.isFinite ? now.addingTimeInterval(-pause) : nil)
            }
            betweenTimed(now)
            // How long sweeps measure: from a sweep's drawing's end to the next one's start (none with a capture
            // between them, which the next sweep waits for; none read back to back, behind or after a pause inside
            // the drawing, whose times say nothing of it).
            if let last = bursts.last, last.end > (captureEnded ?? .distantPast), before != partialBurst,
              Self.learnsMeasure(
                gap: now.timeIntervalSince(last.end), backToBack: backToBack, fellBehind: drawingFellBehind,
                paused: drawingPaused)
            {
              measureGaps = Array((measureGaps + [now.timeIntervalSince(last.end)]).suffix(4))
            }
            if bursts.started == partialBurst { firstDrawingBegan(at: now, opens: opensDrawing(event)) }
            let afterTooSoon = before == partialBurst && firstTooSoon
            if afterTooSoon { firstSweep = bursts.started }  // the first sweep, measured after the redraw
            afterRedraw = before == partialBurst && burstBytes < Self.sweepDrawingBytes && !afterTooSoon
            // A sweep counted as its drawing begins; the live screen's first once its size says it was a sweep's.
            let firstCounted = before == partialBurst && !afterRedraw && !afterTooSoon
            let newCounted = bursts.started != partialBurst
            if firstCounted || newCounted {
              let firstEnded = bursts.last?.end
              lock.locked {
                if firstCounted {
                  sweepCount += 1
                  drawingSweeps[before] = sweepCount
                  if let firstEnded { sweepEnds[sweepCount] = firstEnded }  // over already
                }
                if newCounted {
                  sweepCount += 1
                  drawingSweeps[bursts.started] = sweepCount
                }
              }
            }
            if burstBytes > 0, before != partialBurst { burstSizes = Array((burstSizes + [burstBytes]).suffix(4)) }
            if let last = bursts.last, burstBytes >= 20_000, last.end.timeIntervalSince(last.start) >= 0.02, !drawingPaused,
              !drawingFellBehind, !backToBack
            {
              drawingRates = Array((drawingRates + [Double(burstBytes) / last.end.timeIntervalSince(last.start)]).suffix(4))
            }
            drawingPaused = false
            drawingFellBehind = unseenOfIt > 0  // begun maybe as the reading thread was away
            if before == firstSweep, !firstSweepTail, burstBytes > 0 { firstSweepBytes = burstBytes }
            burstBytes = 0
            // The sweep drawn began as the drawing before ended (or a capture sent with that drawing did), or when the
            // live screen started, if that came later (no drawing seen since) or the drawing before wasn't a sweep's.
            // With no drawing before it seen, a measuring before it (for the live screen's first, as worked out as it
            // began).
            let drawingBefore =
              afterRedraw
              ? nil
              : (bursts.last?.end ?? ended?.end).map { end in
                backToBack ? knownMeasure.map { min(end, now.addingTimeInterval(-$0)) } ?? end : end
              }
            let measured =
              drawingBefore == nil
              ? bursts.started == firstDrawing ? firstSweepBegan : knownMeasure.map { now.addingTimeInterval(-$0) }
              : nil
            drawingSweepBegan = [drawingBefore, streamStartedAt, captureEnded, measured].compactMap { $0 }.max()
            // A sweep measures before it's drawn: begun less than most of a measuring before its drawing, it began
            // later than it did as far as what was read says (the drawing or capture before it read from what the Mac
            // kept while the session was held up, its time as parsed too late): a measuring before its drawing.
            if let measure = knownMeasure, let began = drawingSweepBegan, now.timeIntervalSince(began) < 0.8 * measure {
              drawingSweepBegan = now.addingTimeInterval(-measure)
            }
            // A sweep's drawing begun where a sweep's begins (not the rest of one, paused inside, taken for another;
            // not the live screen's first, which no read goes with).
            if opens, bursts.started != partialBurst {
              drawingOpened = (bursts.started, drawingSweepBegan, bursts.drawingSince)
            }
          }
          burstBytes += Self.headerBytes + Self.promptBytes + Self.pixelBytes(event)
          // The first region of a drawing after the one wanted, the drawing still going on: what's due to go with it
          // sent now (a capture, a read: both together, the capture first), to run after this drawing.
          // Not while a touch is down: the analyzer runs it once the touch is over, and its shell takes the release only
          // after that (up to 20 s of nothing, firmware `cmd_capture` with a marker held).
          let capture = touchHeld == nil && captures.goes(with: bursts.started)
          let read = sendAtDrawing.map { bursts.started > $0.after } ?? false
          if capture || read, bursts.started > before, bursts.started != partialBurst, let port {
            // Behind it: what's seen waiting, or what the analyzer may have drawn of it while the reading thread was
            // away after it could begin (`unseen`). Away longer than the rest of a drawing takes, its first region may be
            // from one over already, and what's due would reach the analyzer in the next sweep (measured, cutting it;
            // drawn, reading it), however little is seen waiting.
            let behind = max(unparsed + port.waiting(), unseenOfIt)
            if inTime(behind: behind) {
              var lines: [String] = []
              if capture {
                captures.sent()  // (the stream looks for its screen since it was armed: `armCapture`)
                lines.append("capture rle")
              }
              let pending = read ? sendAtDrawing : nil
              if let pending {
                sendAtDrawing = nil
                // Its reply is the text from now on: maybe without its echo (`LiveReply`), never with earlier text;
                // after a capture sent with it, the text after the capture's screen.
                liveReply = LiveReply(command: pending.line, echoOptional: true)
                liveAnswer = nil
                answeredAfter = nil
                lines.append(pending.line)
              }
              #if DEBUG
                if let pending, pending.line.lowercased().hasPrefix("data") { lateSendIfAsked() }
              #endif
              if (try? port.write(lines.map { $0 + "\r" }.joined())) != nil, let pending {
                sentWith = (bursts.started, drawingSweepBegan, bursts.drawingSince)
                readSent(pending.line)
                // How far behind the stream the session is as it sends a read (the bytes come at `drawingRate`).
                Self.log.info(
                  "\(pending.line, privacy: .public) sent with sweep \(self.bursts.started)'s drawing, \(behind) bytes behind its first region"
                )
              }
            } else if !lateLogged {
              lateLogged = true
              Self.log.notice(
                "\(read ? self.sendAtDrawing?.line ?? "" : "capture rle", privacy: .public) waits for the next drawing: \(behind) bytes behind this one's first region\(unseenOfIt > 0 ? " (seen or not: the reading thread away as it may have begun)" : "", privacy: .public), drawings of \(self.typicalDrawing ?? 0) bytes"
              )
            }
          }
          // After what's due with the drawing went: the copy as it was before this drawing, sweeping or not.
          if bursts.started > before, opens { sweepOpened(on: screen) }
        }
      case .capture:
        // The whole screen, after its drawing: the next sweep began as it ended. The armed one's, or one sent before it
        // was armed (`LiveCaptures`).
        captures.arrived()
        captureEnded = cameAt(behind: unparsed)
        drawingOver = bursts.started
        copyStaleUntil = nil  // the copy whole again
      case .text: break
      }
      screen.apply(event)
      changed()
    }
    // One came before the armed one went (with a drawing begun in this same piece, perhaps): its screen looked for.
    if captures.takeLookAgain() { stream?.expectsCapture = true }
  }

  static let headerBytes = 14
  static let promptBytes = 4
  static func pixelBytes(_ event: ScreenStream.Event) -> Int {
    switch event {
    case .fill: return 2
    case let .bulk(_, _, width, height, _): return width * height * 2
    case .text, .capture: return 0
    }
  }

  /// Whether a read sent now, at a drawing's first region with `behind` bytes of the stream not parsed yet, reaches
  /// the analyzer while it still draws: the latest drawings say how much is to come (the median of four, so a small
  /// redraw among them doesn't hold reads back; less this region and what's behind it), with room for the read to get
  /// there; before they're known, under 16 KB behind. Read from what the Mac kept (`fellBehindBytes` or more behind),
  /// the smallest of them that's a sweep's (half the median or more) says it: a drawing 21 KB under the median, read
  /// whole from a backlog, was taken for one still drawn, and the capture sent with it cut the next sweep.
  private func inTime(behind: Int) -> Bool {
    #if DEBUG
      if let test = Self.staleBytesForTests { return chunkBytes + (port?.waiting() ?? 0) < test }
    #endif
    return Self.readsInTime(behind: behind, drawn: burstBytes, sizes: burstSizes, typical: typicalDrawing)
  }

  /// `inTime`'s rule: a read sent at a drawing's first region, with `behind` bytes of the stream not parsed yet and
  /// `drawn` of the drawing so far, reaches the analyzer while it still draws, the latest drawings (`sizes`, their median
  /// `typical`) saying how much is to come. Near the stream (`fellBehindBytes` behind at most), the median less what's
  /// here, with room for the read to get there (2 KB and a twentieth of a drawing). Far behind it, read from what the
  /// Mac's USB driver kept, the drawing may be over already, and its own size isn't known: then the smallest of the
  /// latest that's a sweep's must leave a quarter of a drawing still to come (the latest sizes differ by up to a fifth;
  /// a drawing 144 KB behind its first region, with 21 KB to come by the smallest of the latest, had been over on the
  /// stand-in, its read taking a later sweep's levels). Otherwise the read waits for the next drawing: a sweep later,
  /// the one between counted unread. Before any drawing is known, only under `staleBytes` behind.
  static func readsInTime(behind: Int, drawn: Int, sizes: [Int], typical: Int?) -> Bool {
    guard let typical else { return behind < staleBytes }
    guard behind > fellBehindBytes else { return typical - drawn - behind > 2048 + typical / 20 }
    let size = sizes.filter { $0 >= typical / 2 }.min() ?? typical
    return size - drawn - behind > 2048 + typical / 4
  }

  /// Whether a region is the graph's first cell (its top row, its left edge), where a tinySA draws a sweep from: on a
  /// tinySA Ultra each sweep's drawing began with the cell at (30, 0), 32 by 32, in 186 of 186 measured.
  private func opensDrawing(_ event: ScreenStream.Event) -> Bool {
    guard case let .bulk(x, y, width, height, _) = event else { return false }
    return y == 0 && abs(x - graphLeft) <= 2 && width >= 16 && height >= 16
  }

  /// Whether a region continues the drawing before it rather than begin a sweep's: not at the graph's first cell, where
  /// a sweep's drawing begins (`opens`), and too soon after that drawing's last region for a sweep to have been
  /// measured since. Under 0.1 s (`Bursts.gap`) it's that drawing's still, whatever closed it: the time going by while
  /// the Mac held the reading up, the rest then read from its USB driver's backlog, timed as it came. Longer, under
  /// 0.9 of a measuring, the Mac held up reading it, the analyzer waiting on USB meanwhile; up to 5 s for a drawing
  /// well short of a whole one (`unfinished`).
  static func continuesDrawing(
    pause: TimeInterval, opens: Bool, measure: TimeInterval?, unfinished: Bool
  ) -> Bool {
    guard !opens else { return false }
    if pause < Bursts.gap { return true }
    return measure.map { pause < 0.9 * $0 } == true || (unfinished && pause < 5)
  }

  /// Whether a drawing that began `gap` after the one before it ended was read back to back with it from what the
  /// Mac's USB driver kept: begun within half a measuring of it, with more of the stream waiting behind its first region
  /// than a moment's (`fellBehindBytes`). Its time as parsed then isn't when it came, and the one before ended a
  /// measuring before it. With nothing waiting, the gap is the analyzer's own: a measuring shorter than the one learned
  /// (a wider RBW set at the analyzer, say), learned in turn.
  static func readBackToBack(gap: TimeInterval, measure: TimeInterval, behind: Int) -> Bool {
    gap < 0.5 * measure && behind > fellBehindBytes
  }

  /// Whether the time from a drawing's end to the next one's start says how long sweeps measure. Not when the next was
  /// read back to back with it or the Mac read either behind the stream: the gap is then the Mac's. Not after a drawing
  /// whose reading the Mac paused inside: its last regions were parsed late, so its end is late and the gap short,
  /// and learned it would lower the measuring, which tells a pause inside a drawing from a new sweep. Not a gap of 5 s
  /// or more, which is no sweep's.
  static func learnsMeasure(gap: TimeInterval, backToBack: Bool, fellBehind: Bool, paused: Bool) -> Bool {
    gap >= Bursts.gap && gap < 5 && !backToBack && !fellBehind && !paused
  }

  /// Sweeps' ends and reads kept as the sweeps go by (`count` counted so far): the latest 2,000 or so, and all from
  /// `keptFrom` on while a recording keeps them (it counts each sweep it shows, however long it runs).
  static func prune(ends: inout [Int: Date], read: inout Set<Int>, count: Int, keptFrom: Int?) {
    guard ends.count > 2_500 + max(0, count - (keptFrom ?? count)) else { return }
    let oldest = min(count - 2_000, (keptFrom ?? .max) - 1)
    ends = ends.filter { $0.key > oldest }
    read = read.filter { $0 > oldest }
  }

  /// The graph's left edge for a live screen starting over the picture as last seen: where its grid was `found`; with
  /// the grid hidden (a keypad, a menu over it), the edge found `last` on this connection; else the tinySA's own (its
  /// firmware draws the graph from x = 30 on both models); else an eighth of the screen.
  static func graphLeft(found: Int?, last: Int?, width: Int, tinySA: Bool) -> Int {
    found ?? last ?? (tinySA ? 30 : width / 8)
  }

  /// The graph's left edge where `screen` shows the graph, or a menu beside it; nil on a screen that draws no sweeps.
  static func graphLeftShown(on screen: Snapshot) -> Int? {
    ScreenState.of(screen).drawsSweeps ? Graph.find(on: screen)?.left : nil
  }

  /// A `data 2` sent with the drawing under way: in flight until its reply (`heard`), or the job's end.
  private func readSent(_ line: String) {
    guard line.split(separator: " ").map({ $0.lowercased() }) == ["data", "2"],
      let sweep = drawingSweeps[bursts.started]
    else { return }
    lock.locked { _ = readsInFlight.insert(sweep) }
  }

  /// A drawing just over (no region for a moment, or the next begun): when it ended, for the sweep it is.
  private func drawingEndedNoted() {
    if bursts.count < drawingsEnded { drawingsEnded = bursts.count }  // a drawing opened again: over later
    guard bursts.count > drawingsEnded else { return }
    drawingsEnded = bursts.count
    guard let last = bursts.last, let sweep = drawingSweeps[bursts.count] else { return }
    lock.locked {
      sweepEnds[sweep] = last.end
      Self.prune(ends: &sweepEnds, read: &sweepsRead, count: sweepCount, keptFrom: sweepEndsKept.values.min())
    }
  }

  /// When what was just parsed came: now, less the time the bytes already come after it took to come at the rate the
  /// analyzer sends (the Mac behind on the stream, busy), 2 s at most. So a sweep's times, and the gaps between
  /// drawings, are the analyzer's, not when the Mac got round to them. The stream is read whole before it's parsed
  /// (`SerialPort.readAll`), what the Mac's USB driver kept for a reader held up among it.
  private func cameAt(behind unparsed: Int) -> Date {
    guard let rate = drawingRate, rate > 0 else { return Date() }
    let behind = unparsed + (port?.waiting() ?? 0)
    return Date().addingTimeInterval(-min(Double(behind) / rate, 2))
  }

  /// Whether the live screen's first sweep since it came back is being drawn with enough left to draw for a command
  /// written now to come before it's over: a quarter of a drawing at least, as the latest drawings' sizes say (the Mac
  /// busy, a write may wait a moment), and nothing come yet that the analyzer sends only once a drawing is done.
  /// Only that first one: elsewhere a drawing seen in two parts (the Mac's reading held up for a moment) could have
  /// less to go than its bytes say.
  private func inTimeDuring(behind: Int) -> Bool {
    #if DEBUG
      if let test = Self.staleBytesForTests, behind >= test { return false }
    #endif
    guard bursts.drawing, let first = firstSweep, bursts.started == first, drawingOver < first,
      let typical = typicalDrawing,
      // Read as it came: the reading thread not away a while since this drawing could begin, nor since its latest
      // read (what the analyzer drew meanwhile unseen, however little waits).
      unseen(after: drawingEarliest) == 0, Date().timeIntervalSince(streamReadAt ?? .distantPast) < Bursts.gap
    else { return false }
    return typical - burstBytes - behind > typical / 4 + 2048
  }

  /// What's due with a drawing, sent at once when it's due with the live screen's first sweep since it came back and
  /// that sweep's drawing is under way with time left: a read asked late, the program slow or the Mac busy, still gets
  /// that sweep, whole, rather than the next. It runs after this drawing, before the next sweep measures anything.
  private func sendDuringDrawing() throws {
    // What's come meanwhile parsed first, all of it (`readAll`): the drawing may be over by now, the next sweep
    // measuring, where a read would cut it; or it may have sent the read with a drawing begun since.
    if sendAtDrawing != nil, bursts.drawing, let port {
      let bytes = try readStream(port, timeout: 0)
      if !bytes.isEmpty {
        lastData = Date()
        draw(bytes)
      }
    }
    guard let due = sendAtDrawing, bursts.drawing, bursts.started > due.after, let port,
      inTimeDuring(behind: port.waiting())
    else { return }
    sendAtDrawing = nil
    liveReply = LiveReply(command: due.line, echoOptional: true)
    liveAnswer = nil
    answeredAfter = nil
    try port.write(due.line + "\r")
    sentWith = (bursts.started, drawingSweepBegan, bursts.drawingSince)
    readSent(due.line)
    Self.log.info(
      "\(due.line, privacy: .public) sent while sweep \(self.bursts.started) is drawn, \(self.burstBytes) bytes in, \(port.waiting()) bytes behind"
    )
  }

  /// Whether a command for the analyzer's shell, written now, comes before the next sweep's drawing begins: no drawing
  /// under way, and the last one over less than half a measuring ago (the sweep after it measuring), or so long ago
  /// that the analyzer isn't sweeping as it was. Firmware v1.4-333 drops what its shell sends while its USB output is
  /// full of a drawing: a command written as the next drawing began lost its echo and reply, and its job waited out
  /// its whole timeout (10 s for `status`), the jobs behind it too. Before the measuring is known, whenever no drawing
  /// is under way.
  private var shellCanGo: Bool {
    Self.shellCanGo(
      drawing: bursts.drawing, ended: bursts.last?.end, began: sweepBeganBeforeOn, measure: knownMeasure,
      on: refreshOnAt, now: Date())
  }

  /// The same from what's known: whether a drawing is under way (`drawing`), when the last one `ended`, how long a sweep
  /// measures, and when the live screen came `on`, the sweep then under way having `began` (nil: not known).
  ///
  /// With no drawing seen since it came on, one may be under way, its next regions not here yet, or about to begin. A
  /// `marker` read after a setting lost its reply so, 6 of 60 on a ZS406 up to 1.9.0: a setting takes the live screen
  /// off for about as long as a sweep measures, so the read went out 1 to 3 ms before the drawing began. So the command
  /// goes a tenth of a second after the live screen came on (`Bursts.gap`, a drawing's regions come milliseconds apart)
  /// where the sweep under way still has more than that to measure. Else it waits for the drawing to show and pass, for
  /// as long as a sweep measures, a second at most: an analyzer that draws nothing (a keypad open, paused, a slow sweep)
  /// holds one command no longer than that.
  static func shellCanGo(
    drawing: Bool, ended: Date?, began: Date?, measure: TimeInterval?, on: Date?, now: Date
  ) -> Bool {
    guard !drawing else { return false }
    guard let ended else {
      guard let on else { return true }
      let shown = now.timeIntervalSince(on)
      guard shown >= Bursts.gap else { return false }
      // A sweep's shortest measuring where it isn't known (a setting just changed it).
      if let began, now.timeIntervalSince(began) < (measure ?? 0.4) - Bursts.gap { return true }
      return shown > min(measure ?? 1, 1) + 2 * Bursts.gap
    }
    guard let measure else { return true }
    let since = now.timeIntervalSince(ended)
    return since < max(0.5 * measure, Bursts.gap + 0.05) || since > measure + 1
  }

  /// The latest drawings' size: the median of four, so a small redraw among them doesn't count for much.
  private var typicalDrawing: Int? {
    guard !burstSizes.isEmpty else { return nil }
    let sorted = burstSizes.sorted()
    return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
  }

  /// How long a read sent with a drawing waits for its reply: a few sweeps' time (its drawing over, the reply sent).
  static func replyWait(_ sweep: TimeInterval?) -> TimeInterval { max(3, 3 * (sweep ?? 1.5)) }

  /// The live screen's first drawing began: whether it's a sweep's own, as `partialBurst` says. Begun most of a sweep's
  /// measuring after the sweep under way began for sure, it's that sweep's, begun a measuring before, or when the sweep
  /// began for sure if it was under way as the live screen came on (its regions at once after `refresh on`). Sooner, or
  /// at once after `refresh on` before a whole measuring, it's what the analyzer redraws as it resumes.
  private func firstDrawingBegan(at now: Date, opens: Bool) {
    firstTooSoon = false
    firstSweepBegan = nil
    guard sweepStartKnown, let start = streamStartedAt else { return }
    let since = now.timeIntervalSince(start)
    // Under way as the live screen came on: its regions at once after `refresh on`, and not from the graph's first cell
    // (a drawing seen from its start begins there).
    let atOnce = !opens && (refreshOnAt.map { now.timeIntervalSince($0) < 0.05 } ?? false)
    // How long a sweep measures not known yet (a setting just changed it): the rest of a drawing under way as the
    // live screen came on is no sweep counted (the next sweep began as it ended, or that one, unread, did); a drawing
    // begun afterwards is taken for a sweep's once its size says so, as ever.
    guard let measure = knownMeasure else {
      firstTooSoon = atOnce
      Self.log.notice(
        "live screen's first drawing \(since, format: .fixed(precision: 3)) s after the sweep began, no measuring known: \(atOnce ? "under way as it came on, no sweep" : "taken for a sweep's once its size says so", privacy: .public)"
      )
      return
    }
    if since < 0.8 * measure || (atOnce && since < 0.95 * measure) {
      firstTooSoon = true
    } else {
      partialBurst = nil
      firstSweep = firstDrawing
      firstSweepTail = atOnce
      firstSweepBegan = atOnce ? start : max(start, now.addingTimeInterval(-measure))
    }
    Self.log.notice(
      "live screen's first drawing \(since, format: .fixed(precision: 3)) s after the sweep began, \(measure, format: .fixed(precision: 3)) s measured: \(self.partialBurst == nil ? "a sweep's" : self.firstTooSoon ? "too soon for a sweep" : "not a sweep's for sure", privacy: .public)"
    )
  }

  static func pixels(_ event: ScreenStream.Event) -> Int {
    switch event {
    case let .fill(_, _, width, height, _), let .bulk(_, _, width, height, _): return width * height
    case .text, .capture: return 0
    }
  }

  /// Text for a log line: its first 300 characters, returns and newlines shown.
  static func shown(_ text: String) -> String {
    String(text.prefix(300)).replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\n", with: "\\n")
  }

  /// The drawings' sizes learned afresh: another span or layout, or the live screen started again.
  private func drawingsChanged() {
    burstSizes.removeAll()
    burstBytes = 0
  }

  /// The screen changed: the window shows it soon, and a frame is taken once the sweep is drawn.
  private func changed() {
    dirty = true
    lastChange = Date()
    if frameDue == nil { frameDue = lastChange }
  }

  /// A frame once the regions pause for 100 ms, a sweep drawn (within one they come a few milliseconds apart, with a
  /// pause of tens of milliseconds while a big waterfall scrolls; between sweeps the analyzer measures, about half a
  /// second at its usual speed), or every half second while they keep coming.
  private func recordFrameWhenDrawn() {
    guard let frameDue else { return }
    let now = Date()
    if now.timeIntervalSince(lastChange) >= 0.1 {
      recordFrame(ofDrawing: mode == .stream ? bursts.started : nil, endedAt: lastRegionAt)  // just drawn, whole
    } else if now.timeIntervalSince(frameDue) >= 0.5 {
      recordFrame()
    }
  }

  /// `drawing`: the frame shows that drawing whole (`Bursts.started`'s numbers, as reads over the live screen give
  /// their sweep), kept as its sweep's own picture, with when its last region came (`endedAt`, as reads time their
  /// sweeps), not when a busy Mac got round to the picture.
  private func recordFrame(ofDrawing drawing: Int? = nil, endedAt: Date? = nil) {
    frameDue = nil
    guard let screen else { return }
    // The live screen just back after a pause: the copy is the screen as last seen with what's drawn since, until the
    // whole capture lands. New labels over the trace at the old levels (a reference level set meanwhile), read as noise
    // 10 dB high on a tinySA Ultra+: the frame is marked, and what reads levels from pictures passes it over. Shown and
    // recorded as any other.
    var snapshot = screen.snapshot()
    if floorSettles.pictures > 0 || Date() < floorSettles.until {
      snapshot.floorMaySettle = true
      if drawing != nil || mode != .stream { floorSettles.pictures -= 1 }  // a sweep drawn whole
    }
    if let until = copyStaleUntil {
      if Date() < until {
        snapshot.levelsMayBeStale = true
      } else {
        copyStaleUntil = nil
        Self.log.notice(
          "no whole capture \(Self.copyStaleLongest, format: .fixed(precision: 0)) s after the live screen came back: pictures no longer marked as maybe stale"
        )
      }
    }
    if let drawing, drawing > 0, !snapshot.levelsMayBeStale {
      lock.locked {
        sweepPictures[drawing] = (snapshot, endedAt ?? Date())
        sweepPictures = sweepPictures.filter { $0.key > drawing - Self.sweepPicturesKept }
      }
    }
    took(snapshot, at: Date())
  }

  /// Each sweep's own picture over the live screen, by its drawing's number, the latest `sweepPicturesKept`: a read
  /// held back (the Mac behind the drawing, `inTime`) leaves its sweep unread, and a program reading every sweep gets
  /// that sweep's levels from its picture instead (`Automation`'s `trace`).
  private var sweepPictures: [Int: (snapshot: Snapshot, time: Date)] = [:]
  static let sweepPicturesKept = 64

  /// The picture of a sweep drawn over the live screen, by the number reads give it (`ConsoleRun.Sent.sweep`), while
  /// it's among the latest kept, and when its drawing ended.
  public func picture(ofSweep sweep: Int) -> (snapshot: Snapshot, time: Date)? { lock.locked { sweepPictures[sweep] } }

  /// Until when the copy of the screen may be stale (`recordFrame`): set as the live screen comes back after a pause
  /// (`resumeStream`), and cleared as a whole capture lands on the copy (`copyStaleLongest` at most).
  private var copyStaleUntil: Date?
  static let copyStaleLongest: TimeInterval = 20

  /// The noise floor may come down soon (`Snapshot.floorMaySettle`): for `seconds`, and for the next few sweeps however
  /// long they take.
  private func floorMoves(for seconds: TimeInterval) {
    floorSettles = (max(floorSettles.until, Date().addingTimeInterval(seconds)), Self.floorSettlesPictures)
  }
  private var floorSettles: (until: Date, pictures: Int) = (.distantPast, 0)
  /// AUTO's 30 dB may be from before this connection (the app put AUTO back on as it last quit), and the attenuation
  /// hold takes AUTO over once the set-up is read, some 6 s after connecting on an idle Mac.
  static let floorSettlesAfterConnecting: TimeInterval = 30
  static let floorSettlesAfterSetting: TimeInterval = 15
  static let floorSettlesPictures = 4

  #if DEBUG
    /// Frames stored and handed out on the thread reading the analyzer, as before the frames queue
    /// (TINYSA_SCREEN_SYNC_FRAMES=1): for a check to show what the queue saves under load.
    static let syncFramesForTests = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SYNC_FRAMES"] == "1"
  #endif

  /// The frame, marked if its labels are new over the trace drawn for those before (`Snapshot.traceIsOld`). Frame by
  /// frame in order, on the frames queue.
  private func marked(_ snapshot: Snapshot, at time: Date) -> Snapshot {
    guard oldTraces.isOld(snapshot, at: time) else { return snapshot }
    Self.log.info("a frame's labels are new and its trace the one before: no levels read from it")
    var snapshot = snapshot
    snapshot.traceIsOld = true
    return snapshot
  }
  private var oldTraces = OldTraceWatch()

  /// A frame: to the recorder, and whoever else wants frames, on the frames queue.
  private func took(_ snapshot: Snapshot, at time: Date) {
    #if DEBUG
      if Self.syncFramesForTests {
        lock.locked { pictureCameAt = time }
        let snapshot = marked(snapshot, at: time)
        recorder.add(snapshot, at: time)
        for handler in lock.locked({ frameHandlers.map(\.handler) }) { handler(snapshot, time) }
        return
      }
    #endif
    let bytes = snapshot.pixels.count * MemoryLayout<UInt32>.size
    let (queued, letGo, waiting) = lock.locked { () -> (Bool, Int, Int) in
      pictureCameAt = time
      guard framesQueuedBytes + bytes <= Self.framesWaitingBytes || framesQueued == 0 else {
        framesLetGo += 1
        letGoTimes.append(time)
        if letGoTimes.count > 1_000 { letGoTimes.removeFirst(letGoTimes.count - 1_000) }
        return (false, framesLetGo, framesQueued)
      }
      framesQueued += 1
      framesQueuedBytes += bytes
      framesDeepest = max(framesDeepest, framesQueued)
      return (true, framesLetGo, framesQueued)
    }
    guard queued else {
      if letGo == 1 || letGo % 50 == 0 {
        Self.log.notice("\(letGo) frames let go: \(waiting) waiting already, half a gigabyte (the Mac far behind)")
        onFramesLetGo?(letGo)
      }
      return
    }
    let handlers = lock.locked { frameHandlers.map(\.handler) }
    frames.async { [recorder] in
      let snapshot = self.marked(snapshot, at: time)
      recorder.add(snapshot, at: time)
      for handler in handlers { handler(snapshot, time) }
      self.lock.locked {
        self.framesQueued -= 1
        self.framesQueuedBytes -= bytes
      }
    }
  }

  private func sendTaps() throws {
    if lock.locked({ !taps.isEmpty }) { lock.locked { settingsChanges += 1 } }  // a click may change a setting
    while let line = lock.locked({ taps.first }) {
      let parts = line.split(separator: " ")
      var heldFor: TimeInterval?
      if parts.count == 3, let x = Int(parts[1]), let y = Int(parts[2]) {
        // A release too soon after its touch, or a touch too soon after the release before it, waits. Over the live
        // screen it waits for a later turn, the stream read meanwhile: the analyzer looks for a touch only between its
        // drawings, and a drawing it sends while the stream isn't read finishes only once the Mac's USB driver has
        // room for it. A release also waits while the drawing the touch came into is still coming (as read), so the
        // analyzer has looked before the release clears the touch, however long a busy Mac takes to read it (up to
        // 1.7, 1.5 s at most, and a click cleared early did nothing), unless the drawing has no end, as one the touch
        // itself has the analyzer draw (`releaseWaits`).
        var wait: TimeInterval = 0
        if parts[0] == "release", let touchedAt {
          let held = Date().timeIntervalSince(touchedAt)
          heldFor = held
          wait = Self.shortestTouch - held
          if mode == .stream, wait <= 0, bursts.drawing, !drawingEndless(),
            Self.releaseWaits(held: held, behind: port?.waiting() ?? 0)
          {
            return
          }
        }
        if parts[0] == "touch", touchHeld == nil, let releasedAt {
          wait = Self.shortestGap - Date().timeIntervalSince(releasedAt)
        }
        if wait > 0, mode == .stream { return }
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        if parts[0] == "touch", touchHeld == nil { touchedAt = Date() }
        touchHeld = parts[0] == "touch" ? (x, y) : nil
        if touchHeld == nil {
          touchedAt = nil
          releasedAt = Date()
        }
      }
      lock.locked {
        _ = taps.removeFirst()
        tapTyped = Date()
      }
      lastTap = Date()
      // Said in the Mac's log, so a click that didn't take can be told from one that never went.
      let held = heldFor.map { String(format: " after %.2f s", $0) } ?? ""
      let drawing = bursts.drawing ? "while a drawing comes" : "between drawings"
      Self.log.notice("tap: \(line, privacy: .public)\(held, privacy: .public), \(drawing, privacy: .public)")
      if mode == .stream {
        try port?.write(line + "\r")  // its echo comes back between regions, as text
      } else {
        _ = try command(line)  // its echo and prompt read here: no live screen to carry them
      }
      #if DEBUG
        if parts.first == "release" { lateReleaseIfAsked() }
      #endif
    }
  }

  /// A value typed for a number keypad, once the taps before it are typed and no touch is down: `text VALUE`, written
  /// as a tap is (over the live screen its echo comes between regions), if the copy shows a number keypad still. The
  /// keypad's loop ends on it at once, and the analyzer draws its graph again. A tap just released may close the keypad
  /// (its erase key with nothing typed, a unit key), so the value waits `typedAfterTap` after it, and then for the copy
  /// to hold what the analyzer did with it: a read of the live screen from then on that finds nothing more coming (or
  /// a capture). Held up longer than that (a busy Mac), the session's copy is still the keypad as it was, while the
  /// analyzer closed it as the release came and waits on USB to send its graph: `text` would reach a closed keypad,
  /// setting the last one's value and closing the next one opened at once. With no live screen (quiet, or off after a
  /// job and kept off while another waits for the keypad to close), no read comes: a picture is taken for it.
  private func sendTyped(_ screen: Framebuffer) throws {
    guard touchHeld == nil, lock.locked({ taps.isEmpty && !typed.isEmpty }) else { return }
    lock.locked { settingsChanges += 1 }  // a value typed for a keypad sets a setting
    if let releasedAt {
      let after = releasedAt + Self.typedAfterTap
      guard Date() >= after else { return }
      if (copiedAt ?? .distantPast) < after {
        switch mode {
        case .quiet:
          try takePicture()
        case .stream where streamOff:
          try Capture.apply(capture(screen.size), to: screen)
          copyStaleUntil = nil  // the copy whole again
          changed()
        case .stream, .poll:
          return  // read on this turn: the live screen, or a picture polled
        }
        guard (copiedAt ?? .distantPast) >= after else { return }
      }
    }
    guard
      let (value, done) = lock.locked({ () -> (String, @Sendable (Bool) -> Void)? in
        guard taps.isEmpty, !typed.isEmpty else { return nil }
        let first = typed.removeFirst()
        return (first.value, first.done)
      })
    else { return }
    guard ScreenState.of(screen.snapshot()) == .numberKeypad else {
      Self.log.notice("typed: text \(value, privacy: .public) not sent, no number keypad on the copy")
      done(false)
      return
    }
    let line = "text " + value
    lastTap = Date()
    let drawing = bursts.drawing ? "while a drawing comes" : "between drawings"
    Self.log.notice("typed: \(line, privacy: .public), \(drawing, privacy: .public)")
    if mode == .stream {
      try port?.write(line + "\r")
    } else {
      _ = try command(line)
    }
    done(true)
  }

  /// How long a typed value waits after a tap's release: the analyzer acts on the release when its keypad next looks,
  /// and a closed keypad's graph comes over the live screen in a tenth of a second or so.
  static let typedAfterTap: TimeInterval = 0.5

  /// Values typed for a keypad and not yet typed on the console, taken back (Escape, the keypad gone from the picture):
  /// each one's `done` told it didn't go.
  public func withdrawTyped() { dropTyped() }

  /// Values typed that won't go: the analyzer let go of, or a feeder's now.
  private func dropTyped() {
    let dropped = lock.locked { () -> [@Sendable (Bool) -> Void] in
      defer { typed.removeAll() }
      return typed.map(\.done)
    }
    for done in dropped { done(false) }
  }

  // MARK: The console

  /// A clean console: a live screen left on by a program that ended is turned off first, then a prompt.
  private func greet() throws {
    guard let port else { return }
    try port.write("refresh off\r")
    _ = try readFor(0.3)
    port.discardInput()
    pending.removeAll()
    try port.write("\r")
    _ = try readUntil(Self.prompt, timeout: 2)
    // A touch left down by a program that ended mid-tap keeps the analyzer waiting, its sweep stopped: a release frees
    // it, and does nothing when no touch is down.
    _ = try command("release")
    pending.removeAll()
  }

  /// Sweeps' drawings begun, one after another, while the copy showed a screen that isn't known (`ScreenState.other`).
  /// Such a screen is taken to wait for a touch, no sweep running, and none is drawn on one that does (the analyzer's
  /// version: words, no cell of the graph). So sweeps drawn there say the graph is on the analyzer's screen whatever
  /// the copy shows: the copy is stale (the analyzer left that screen unseen: the live screen off, the Mac asleep), or
  /// its graph isn't told from the picture (a grid in another colour).
  private var sweepsOnUnknown = 0
  /// The copy shows a screen that isn't known while sweeps are drawn: a whole capture is due (`checkStream`), once.
  private var copyStale = false
  /// How many sweeps drawn on a screen that isn't known say the analyzer sweeps. The first may be the graph drawn
  /// again as that screen closes, the copy cleared a moment before.
  static let sweepsThatSayItSweeps = 2

  /// A sweep's drawing begun, at the graph's first cell (`opensDrawing`), the copy as it was before it.
  private func sweepOpened(on screen: Framebuffer) {
    guard state(of: screen) == .other else {
      sweepsOnUnknown = 0
      return
    }
    sweepsOnUnknown += 1
    if sweepsOnUnknown == Self.sweepsThatSayItSweeps {
      copyStale = true
      Self.log.notice("sweeps are drawn on a screen with no graph on it: the analyzer sweeps, a whole capture due")
    }
  }

  /// What the copy shows over the graph (`ScreenState`), as this connection's instrument draws it.
  private func state(of screen: Framebuffer) -> ScreenState {
    ScreenState.of(screen.snapshot(), tinySA: instrument != .nanoVNA)
  }

  /// Whether the analyzer waits on the screen the copy shows, no sweep running: a keypad, a file it couldn't show, or
  /// a screen that isn't known, unless sweeps are seen drawn on it (`sweepsOnUnknown`). With no live screen the copy is
  /// the last picture taken, which nothing draws on: before work is held back for what it shows, a picture is taken
  /// now (a capture is answered on these screens), a second apart at most, so a screen closed since doesn't hold it.
  private func waits(on screen: Framebuffer) throws -> Bool {
    var shown = state(of: screen)
    if shown.isKeypad, mode == .quiet, Date().timeIntervalSince(lastPicture) >= 1 {
      try takePicture()
      shown = state(of: screen)
    }
    return Self.waits(shown, sweepsDrawnOnIt: sweepsOnUnknown)
  }

  static func waits(_ state: ScreenState, sweepsDrawnOnIt sweeps: Int) -> Bool {
    state.isKeypad && !(state == .other && sweeps >= sweepsThatSayItSweeps)
  }

  /// Looks after the live screen every second (not in the middle of a tap). A region skipped (a command's echo landed
  /// inside it) leaves that part of the copy stale until the analyzer happens to draw it again: a whole capture puts it
  /// right. A stream quiet for 3 s may be a paused analyzer or a slow sweep, but also one whose live screen went off (it
  /// turns it off when the Mac sleeps): `refresh on` turns it back on, runs beside the sweep without cutting it short,
  /// and its echo shows the console still answers; without one the analyzer is connected again.
  private func checkStream() throws {
    let now = Date()
    guard now.timeIntervalSince(lastSkipCheck) >= 1, now.timeIntervalSince(lastTap) >= 0.5, touchHeld == nil,
      !streamOff, let stream, let port
    else { return }
    lastSkipCheck = now
    if let probeSent {
      if now.timeIntervalSince(probeSent) > 2 { throw Failure.noAnswer }
      return
    }
    if stream.skipped > skippedSeen {
      try resync()
    } else if copyStale {
      copyStale = false
      try resync()
    } else if now.timeIntervalSince(lastData) >= 3 {
      try port.write("refresh on\r")
      probeSent = now
      lastData = now
    }
  }

  /// The stream read whole (`SerialPort.readAll`), noting how long the reading thread was away before it (`lastAway`).
  private func readStream(_ port: SerialPort, timeout: TimeInterval) throws -> [UInt8] {
    let bytes = try port.readAll(timeout: timeout)
    let now = Date()
    awayBeforeRead = streamReadAt.map { max(0, now.timeIntervalSince($0) - timeout) } ?? 0
    streamReadAt = now
    if awayBeforeRead >= Bursts.gap { lastAway = (now.addingTimeInterval(-awayBeforeRead), now) }
    return bytes
  }

  /// A whole capture onto the copy, between the live screen off and on again.
  private func resync() throws {
    try pauseStream()
    try resumeStream()
  }

  /// The live screen off, and whatever was still on its way drawn, up to the echo of `refresh off`: a clean console for
  /// commands.
  private func pauseStream() throws {
    guard let port, let screen, !streamOff else { return }
    // What's come already parsed first, its drawings counted as sweeps: held up a moment, the session finds whole
    // sweeps waiting, which the regions read for the echo below only draw (a GIF's `unread` one short).
    let waiting = try readStream(port, timeout: 0)
    if !waiting.isEmpty {
      lastData = Date()
      draw(waiting)
    }
    // The drawing under way (or just over, no pause after it yet) ends here as far as the live screen goes: its end
    // noted, so its sweep is among those a GIF counts (the drawings start afresh when the live screen comes back).
    if bursts.drawing {
      bursts.tick(.distantFuture)
      drawingEndedNoted()
    }
    streamOff = true
    streamOffAt = Date()
    try port.write("refresh off\r")
    let deadline = Date() + 1
    var seen = ""
    // Up to the prompt after the echo: a prompt read later would be taken for the next command's reply.
    while Date() < deadline {
      if let echo = seen.range(of: "refresh off"), seen[echo.upperBound...].contains("ch> ") { break }
      self.stream?.feed(try port.read(timeout: 0.05)) { event in
        if case let .text(text) = event { seen += text } else { screen.apply(event) }
      }
    }
    pending.removeAll()
  }

  /// The live screen on again (the analyzer drew meanwhile, unseen), then a whole capture onto the copy, sent as the
  /// live screen's first drawing that's a sweep's own begins: it runs between two sweeps and cuts neither. Until it
  /// comes, the copy is the screen as last seen, with what's drawn since.
  private func resumeStream() throws {
    guard screen != nil else { return }
    streamOff = false
    resumeAt = nil
    // Until the whole capture lands (it goes with a sweep's drawing, later on a busy Mac), 20 s after the first resume
    // at most, for a capture that never comes. Frames are marked meanwhile, not held back, and the peak hold reads them
    // once a picture after them shows the scale didn't change. Up to 1.7 the mark came off after 1 to 6 s, whether or
    // not the capture had landed, and pictures that could still be stale were read as true levels.
    let now = Date()
    if copyStaleUntil.map({ $0 <= now }) ?? true {
      copyStaleUntil = now + Self.copyStaleLongest
    }
    if try !startStream() {
      mode = .poll
      return
    }
    armCapture(after: 0)  // with the live screen's first drawing that's a sweep's (its first, or its second)
  }

  /// A capture made ready to go as a drawing after `after` begins: the stream looks for its whole screen from now on,
  /// and for its echo (unless a read's is the one looked for). Never from the parsing itself (the stream is busy then).
  private func armCapture(after: Int) {
    captures.arm(after: after)
    stream?.expectsCapture = true
    if sendAtDrawing == nil { stream?.expectedEcho = Array("capture rle\r\n".utf8) }
  }

  /// The live screen off for jobs (`pauseStream`), and when it comes on again unless another job comes first.
  private var streamOff = false
  private var resumeAt: Date?
  /// How long the live screen stays off after a job: another program's next command usually comes within it (its
  /// reply read, the next sent), and then costs no capture and no `refresh on` before it.
  static let holdOff: TimeInterval = 0.4

  /// After a job: the live screen back on a moment later, when no other job came meanwhile (`pump`).
  private func holdStream() throws {
    guard liveNow else {
      try resumeStream()
      return
    }
    resumeAt = Date() + Self.holdOff
  }

  // MARK: Jobs

  private func runJobs(keypadOpen: Bool = false) throws {
    if borrowAsked != nil { failOwnOnly() }
    // Those queued now (with a keypad open, other programs' commands only: the rest wait until it closes), each taken
    // from the queue only as it starts: one still waiting behind a long one can be taken back (`send`'s time up).
    let ids = lock.locked { jobs.filter { !keypadOpen || $0.job.isConsole }.map(\.id) }
    for (i, id) in ids.enumerated() {
      let next = lock.locked { () -> Job? in
        guard let at = jobs.firstIndex(where: { $0.id == id }) else { return nil }  // taken back meanwhile
        ownOnly.remove(id)
        givesWayNow = givingWay.remove(id) != nil
        return jobs.remove(at: at).job
      }
      guard let job = next else { continue }
      defer { givesWayNow = false }
      if job.mayRestartTraces { lock.locked { settingsChanges += 1 } }
      do {
        switch job {
        case let .sweep(target, done): done(try sweepOrRefuse(target))
        case let .commands(lines, done): done(.success(try run(lines)))
        case let .console(lines, keepGoing, reads, when, done):
          done(.success(try runConsole(lines, keepGoing: keepGoing, reads: reads, when: when)))
        case let .capture(atOnce, noDrawing, done):
          done(.success(try captureNow(atOnce: atOnce, noDrawing: noDrawing)))
        case let .between(lines, since, done):
          let changes = lock.locked { settingsChanges }
          if let since, since != changes {
            done(.failure(.unavailable("The tinySA's settings changed since its levels were read.")), changes, nil)
          } else {
            let (result, drawing) = try runBetween(lines)
            done(result, changes, drawing)
          }
        }
      } catch {
        job.fail(error is Failure ? "The tinySA didn't answer." : "\(error)")
        let later = lock.locked { () -> [Job] in
          let rest = Set(ids.dropFirst(i + 1))
          let failing = jobs.filter { rest.contains($0.id) }
          jobs.removeAll { rest.contains($0.id) }
          return failing.map(\.job)
        }
        for job in later { job.fail("The tinySA didn't answer.") }
        // A command of the window's own that got no answer isn't the analyzer gone while its console answers again
        // once the firmware has given the command up: its sweep took none (a screen that waits for a touch with the
        // graph still on it: a calibration's end, a picture from the SD card). The work failed, the session goes on.
        if case Failure.noAnswer = error, !job.isConsole, try consoleAnswersAgain() {
          Self.log.notice("a command got no answer, the console answers again: the analyzer kept")
          if mode == .stream { try holdStream() } else { changed() }
          return
        }
        throw error
      }
    }
  }

  /// How a program closes a screen that waits for a touch.
  #if STORE_EDITION
    private static let escapeHint = ""
  #else
    private static let escapeHint = " tinysa-screen escape closes it."
  #endif

  private func failJobs(_ reason: String) {
    let waiting = lock.locked { () -> [Job] in
      defer {
        jobs.removeAll()
        ownOnly.removeAll()
      }
      return jobs.map(\.job)
    }
    for job in waiting { job.fail(reason) }
  }

  /// The jobs that are only for the analyzer the app has itself (`ownOnly`) failed: a program feeds the pictures, or
  /// the analyzer is borrowed from it.
  private func failOwnOnly() {
    let failing = lock.locked { () -> [Job] in
      let mine = jobs.filter { ownOnly.contains($0.id) }
      jobs.removeAll { ownOnly.contains($0.id) }
      ownOnly.removeAll()
      return mine.map(\.job)
    }
    for job in failing { job.fail("Another program has the tinySA.") }
  }

  /// Commands sent one after another, the live screen paused meanwhile: their replies. A span one sets (Reset's
  /// `sweep START STOP`, say) is read back after them, so what's said of the span (`status`, programs' reads) is the
  /// new one, not the one read before.
  private func run(_ lines: [String]) throws -> [String] {
    if mode == .stream { try pauseStream() }
    var replies: [String] = []
    for line in lines { replies.append(try command(line)) }
    if lines.contains(where: AnalyzerConsole.setsSpan) {
      lock.locked { lastSpan = nil }  // not the one before, whatever the read back does
      _ = try? readSweep()
    }
    if mode == .stream {
      try holdStream()
    } else {
      changed()
    }
    return replies
  }

  /// Another program's commands: over the live screen while the analyzer sweeps (`runConsoleLive`), else the live
  /// screen paused meanwhile: each one's reply and times, up to a refusal (or, keeping going, every one sent, each
  /// refusal noted).
  private func runConsole(
    _ lines: [String], keepGoing: Bool = false, reads asked: Bool = false, when: ((ScreenState) -> Bool)? = nil
  ) throws -> ConsoleRun {
    guard let screen else { throw Failure.noAnswer }
    var run = ConsoleRun()
    if let when {
      // A copy waiting for its whole capture may not show a menu opened while the live screen was off. The live screen
      // is left on for that capture: turned off again at each try, it never came.
      if mode == .stream, copyStaleUntil.map({ $0 > Date() }) ?? false { return run }
      if mode == .stream { try pauseStream() } else if mode == .quiet { try takePicture() }
      guard when(state(of: screen)) else {
        if mode == .stream { try holdStream() }
        return run
      }
    }
    var from = 0
    // Over the live screen only commands that read (and waitscan, answered from the sweeps drawn): a setting makes
    // the analyzer redraw (a span change: all of it), its prompt lost among the regions, so a job with one goes the
    // paused way, the live screen paused around it.
    let reads = asked || lines.allSatisfy { AnalyzerConsole.onlyReads($0) || AnalyzerConsole.waitsForSweeps($0) }
    // A sweep's time, its measuring and its drawing's size learned afresh: a setting may change them (not one that
    // only sets what's shown, pauses or resumes; nor a span set as it was, read back after).
    let changesTiming = !reads && !lines.allSatisfy(AnalyzerConsole.keepsSweepTiming)
    let onlySpans = lines.allSatisfy { AnalyzerConsole.keepsSweepTiming($0) || AnalyzerConsole.setsSpan($0) }
    let spanBefore = lock.locked { lastSpan?.span }
    let timing = (measureGaps, burstSizes)
    if changesTiming {
      bursts.settingsChanged()
      drawingsChanged()
      measureGaps.removeAll()
    }
    if mode == .quiet, liveNow, reads { try goLive() }  // the live screen back first, for its sweeps to be watched
    if mode == .stream, liveNow, reads {
      if streamOff { try resumeStream() }  // held off after a job the paused way: sweeps are watched on it
      let (live, rest) = try runConsoleLive(lines, keepGoing: keepGoing)
      run = live
      guard let rest else {
        // Done, the analyzer sweeping on; or paused by the program now: no live screen against its endless redraw.
        if !liveNow {
          try pauseStream()
          mode = .quiet
          try pictureIfPaused()
        }
        return run
      }
      // A reply lost among the regions, or the analyzer not sweeping as the live screen shows it: the rest the paused
      // way, a command that only reads sent again, another not (it was sent: told so, not done twice). Whether it
      // sweeps asked first (a paused analyzer redraws its graph without end): paused, the session's next commands go
      // the paused way at once.
      try pauseStream()
      try findPrompt(sent: Date())
      if let status = try? command("status", timeout: 2) { _ = noted("status", status) }
      if !asked, !AnalyzerConsole.onlyReads(lines[rest]), !AnalyzerConsole.waitsForSweeps(lines[rest]) {
        run.stopped = (
          rest, .unanswered,
          "\"\(lines[rest])\" was sent, but its reply was lost. Its effect is unknown."
        )
        try resumeStream()
        return run
      }
      from = rest
    } else if mode == .stream {
      try pauseStream()
    }
    var swept = 0
    /// A command not done, or refused: the run stops there, unless it keeps going.
    func refused(_ i: Int, _ code: ControlReply.Code, _ reason: String) -> Bool {
      if run.stopped == nil, !keepGoing { run.stopped = (i, code, reason) }
      run.refused[i] = (code, reason)
      return !keepGoing
    }
    /// A command the analyzer's sweep never took (no answer until the firmware gave it up): the job's others for the
    /// sweep would each wait as long, the console deaf meanwhile, so they aren't sent.
    var unanswered: String?
    /// A touch the job put down (`touch x y`, again as it moves) and hasn't let go of, from when: let go as the job
    /// ends. While it's down the analyzer doesn't sweep, and the program's own release may never come (refused while
    /// another program holds the analyzer, or the program gone).
    var down: (x: Int, y: Int, at: Date)?
    /// When the job's last touch was let go.
    var upAt: Date?
    for (i, line) in lines.enumerated() where i >= from {
      if AnalyzerConsole.waitsForSweeps(line), try waits(on: screen) {
        if refused(i, .keypad, "A keypad is open on the tinySA, so it isn't sweeping. \"\(line)\" wasn't sent.") { break }
        continue
      }
      // The copy can lag the tinySA's screen (a keypad opened as the live screen went off, or not drawn yet), and a
      // wait for sweeps sent under a keypad leaves the console deaf until a touch on the tinySA: the tinySA's own word
      // first (`keypadOpen`).
      if AnalyzerConsole.waitsForSweeps(line), instrument == .tinySA {
        let open = try keypadOpen()
        if open == true {
          let reason = "A keypad is open on the tinySA, so it isn't sweeping. \"\(line)\" wasn't sent."
          if refused(i, .keypad, reason) { break }
          continue
        }
        if open == nil {
          unanswered = "sweep"
          if refused(i, .timeout, "The tinySA didn't answer \"sweep\". \"\(line)\" wasn't sent.") { break }
          continue
        }
      }
      if let unanswered, AnalyzerConsole.runsInTheSweepThread(line) {
        if refused(i, .timeout, "The tinySA didn't answer \"\(unanswered)\". \"\(line)\" wasn't sent.") { break }
        continue
      }
      // Spaced as the window's taps are: the analyzer sees a touch only when its UI next looks, and a release that
      // comes first takes the touch with it.
      switch AnalyzerConsole.remoteTouch(line) {
      case let .down(x, y)?:
        if down == nil, let upAt { pause(Self.shortestGap - Date().timeIntervalSince(upAt)) }
        down = (x, y, down?.at ?? Date())
      case .up?:
        if let down { pause(Self.shortestTouch - Date().timeIntervalSince(down.at)) }
        down = nil
        upAt = Date()
      case nil: break
      }
      let t0 = Date()
      let reply: String
      do {
        reply = try command(line, timeout: AnalyzerConsole.timeout(for: line)).replacingOccurrences(of: "\r", with: "")
      } catch Failure.noAnswer {
        // No prompt in time: the console found again (a return, its prompt), and the session goes on.
        let waited = Date().timeIntervalSince(t0)
        try findPrompt(sent: t0)
        if AnalyzerConsole.runsInTheSweepThread(line) { unanswered = line }
        // A menu's button can put up a screen that waits for a touch (CONFIG › VERSION), and the console waits too.
        let then =
          line.lowercased().hasPrefix("menu ")
          ? " The tinySA may be showing a screen that waits for a touch, such as its Version screen."
            + Self.escapeHint : ""
        if refused(i, .timeout, "No answer to \"\(line)\" within \(Int(waited.rounded())) s.\(then)") { break }
        continue
      }
      let sent = ConsoleRun.Sent(command: line, reply: reply, t0: t0, t1: Date())
      run.sent.append(sent)
      if let refusal = AnalyzerConsole.refusal(reply, to: line) {
        if refused(i, refusal.code, refusal.reason) { break }
        continue
      }
      let ran = noted(line, reply)
      swept += ran
      if ran > 0 {  // run with the live screen off: none drawn to count
        let now = Date()
        lock.locked {
          for _ in 0..<ran {
            sweepCount += 1
            sweepEnds[sweepCount] = now
          }
        }
      }
      heard(sent)
      // With the live screen off, a picture due after so many of a program's sweeps: now, the analyzer paused as its
      // sweep ended (a later one, the job going on to sweep again, would break off a sweep).
      if ran > 0, mode == .quiet, analyzerPaused {
        sweepsSincePicture += ran
        swept = 0
        let rate = pictureRate
        if rate.sweeps > 0, sweepsSincePicture >= rate.sweeps { try takePicture() }
      }
    }
    // A touch the job left down, let go: a tap then. A program that drags or holds sends its touches and their release
    // in one request.
    if let held = down {
      pause(Self.shortestTouch - Date().timeIntervalSince(held.at))
      let release = "release \(held.x) \(held.y)"
      let t0 = Date()
      do {
        _ = try command(release)
      } catch Failure.noAnswer {
        try findPrompt(sent: t0)
      }
      let after = String(format: "%.2f", t0.timeIntervalSince(held.at))
      Self.log.notice(
        "a program's touch let go as its request ended: \(release, privacy: .public), \(after, privacy: .public) s after"
      )
    }
    // A span the program set (`sweep` with frequencies, `span`, `center`…) read back at once, while the job goes the
    // paused way: reads to come have their frequencies (`peaks`, a recording's) without the analyzer asked between them.
    // (Not after a command the sweep never took: the read back would hold the console as long again, unwaited for.)
    if unanswered == nil, lock.locked({ lastSpan == nil }),
      lines.contains(where: { AnalyzerConsole.setsSpan($0) || AnalyzerConsole.mayChangeSpan($0) })
    {
      _ = try? readSweep()
    }
    if changesTiming, onlySpans, let spanBefore, lock.locked({ lastSpan?.span == spanBefore }) {
      (measureGaps, burstSizes) = timing  // the span as it was: sweeps measure and draw as they did
    }
    if from > 0, mode == .stream {
      // Back from a lost reply: the rest sent, the live screen on again.
      if liveNow { try resumeStream() } else {
        mode = .quiet
        try pictureIfPaused()
      }
      return run
    }
    switch mode {
    case .stream:
      if liveNow {
        try holdStream()
      } else {
        mode = .quiet  // paused by the program: no live screen against its endless redraw
        streamOff = false
        resumeAt = nil
        try pictureIfPaused()  // where it stopped
      }
    case .quiet:
      if liveNow {
        try goLive()
      } else {
        try pictureIfDue(swept: swept)
      }
    case .poll:
      changed()
    }
    return run
  }

  /// Whether a reply over the live screen is a `data` read's numbers and nothing else, as this connection's instrument
  /// lists them: a tinySA's levels, or a NanoVNA's points (`AnalyzerConsole.isNumberList`).
  private func isNumbers(_ reply: String) -> Bool { AnalyzerConsole.isNumberList(reply, from: instrument) }

  /// The app's own commands for the sweep thread, sent together as one sweep's drawing begins (`between`): written in
  /// one go from the parsing at that drawing's first region, as a program's read is (`sendAtDrawing`), the first line's
  /// echo looked for among the regions (the shell echoes it at once, perhaps in the drawing), the rest coming after the
  /// drawing, each line's prompt once the sweep thread has run it. Each line's reply; a failure, nothing sent, without
  /// the live screen or a drawing within a few sweeps' time. A reply lost on the way: the console found again with the
  /// live screen paused a moment, so no prompt of theirs is taken for a later command's reply.
  private func runBetween(_ lines: [String]) throws -> (Result<[String], AnalyzerError>, Int?) {
    guard !lines.isEmpty else { return (.success([]), nil) }
    guard let screen, mode == .stream, liveNow, try !waits(on: screen) else {
      return (.failure(.unavailable("The tinySA's live screen is off.")), nil)
    }
    if streamOff { try resumeStream() }
    let joined = lines.joined(separator: "\r")
    func disarm() {
      sendAtDrawing = nil
      sentWith = nil
      answeredAfter = nil
      liveReply = nil
      liveAnswer = nil
      stream?.expectedEcho = nil
      stream?.expectsPrompt = false
    }
    defer { disarm() }
    liveReply = LiveReply(command: joined)
    liveAnswer = nil
    stream?.expectedEcho = Array((lines[0] + "\r\n").utf8)
    stream?.expectsPrompt = true
    sentWith = nil
    answeredAfter = nil
    sendAtDrawing = (joined, bursts.started - 1)
    lateLogged = false
    try sendDuringDrawing()
    let wait = Self.replyWait(bursts.sweepTime)
    guard try streamUntil(timeout: wait, { sentWith != nil || drawingEndless() }), let drawing = sentWith?.sweep else {
      return (.failure(.unavailable("The tinySA drew no sweep.")), nil)
    }
    let came = try streamUntil(timeout: wait + 0.05 * Double(lines.count)) { liveAnswer != nil }
    if came, let answer = liveAnswer, let replies = LiveReply.replies(answer, to: lines) {
      if let with = sentWith, let began = with.ended {
        let word = lines[0].split(separator: " ").first.map(String.init) ?? ""
        betweenSent = (with.sweep, began, lines.count, word, bursts.sweepTime)
      }
      return (.success(replies), drawing)
    }
    Self.log.notice(
      "No whole reply to \(lines.count) lines sent together with sweep \(self.sentWith?.sweep ?? -1)'s drawing (\(lines[0], privacy: .public) first): text since: \(Self.shown(self.liveReply?.received ?? ""), privacy: .public)"
    )
    // Their prompts may still come: the console found again before anything else is sent.
    disarm()
    try pauseStream()
    try findPrompt(sent: Date())
    try holdStream()
    return (.failure(.failed("The tinySA's reply was lost.")), drawing)
  }

  /// The latest lines sent together with a drawing (`between`): that drawing's number and start, how many and the first
  /// one's word, and how far apart sweeps were drawn before, to log when the next drawing began (`betweenTimed`).
  private var betweenSent: (sweep: Int, began: Date, lines: Int, word: String, sweepTime: TimeInterval?)?

  /// A drawing began at `now`: after lines sent together with the one before it, how long after that one, for the log.
  /// The analyzer runs them after that drawing and the next sweep then measures whole: the time between the two
  /// drawings is a sweep's and what they took. A sweep they cut would take a sweep's measuring more.
  private func betweenTimed(_ now: Date) {
    guard let sent = betweenSent, bursts.started > sent.sweep else { return }
    betweenSent = nil
    guard bursts.started == sent.sweep + 1 else { return }
    let gap = now.timeIntervalSince(sent.began)
    Self.log.notice(
      "\(sent.lines) lines (\(sent.word, privacy: .public)) sent with sweep \(sent.sweep)'s drawing: the next drawing began \(gap, format: .fixed(precision: 3)) s after it, sweeps \(sent.sweepTime ?? 0, format: .fixed(precision: 3)) s apart before"
    )
  }

  /// Another program's commands with the live screen on and the analyzer sweeping (unpaused), so the window, its GIFs
  /// and the program's own get every sweep without a capture, its echo and reply read from the live screen's text.
  /// - The shell's own commands (status, marker, frequencies, version…) are sent in the quiet between sweeps' drawings:
  ///   answered at once, their replies never among the regions.
  /// - Those the firmware runs in its sweep thread (`data`, `vbat`, a setting read back) are sent as a sweep's drawing
  ///   begins: they run after it, before the next sweep measures anything, so no sweep is cut short (sent while one
  ///   measures, it would be, its first points in the levels and on the screen). Their echo may land in a region,
  ///   taken out of it again (`ScreenStream.expectedEcho`).
  /// - `waitscan N` is answered from the sweeps drawn, nothing sent: done as the Nth begins to be drawn, whole then.
  /// - A `data` read gets a sweep not read before, the one whose drawing begins (the analyzer gives its levels whole),
  ///   with that sweep's times: t0 when it began, t1 when it ended (its drawing began).
  /// The run, and where a reply was lost (the rest then goes the paused way), or nil.
  private func runConsoleLive(_ lines: [String], keepGoing: Bool = false) throws -> (ConsoleRun, Int?) {
    guard let port, let screen else { throw Failure.noAnswer }
    var run = ConsoleRun()
    /// A command not done, or refused: the run stops there, unless it keeps going.
    func refused(_ i: Int, _ code: ControlReply.Code, _ reason: String) -> Bool {
      if run.stopped == nil, !keepGoing { run.stopped = (i, code, reason) }
      run.refused[i] = (code, reason)
      return !keepGoing
    }
    // Sweeps by the number each burst gets as it begins (`Bursts.started`): the one drawn last, or being drawn, is new
    // for a read unless it was read before.
    var readAfter = max(bursts.started - 1, lastReadSweep)
    /// A command for the sweep thread made ready to go at the first region of a drawing after sweep `after`, sent from
    /// the parsing (`draw`): its reply and echo looked for from then.
    func arm(_ line: String, after: Int) {
      liveReply = LiveReply(command: line)
      liveAnswer = nil
      stream?.expectedEcho = Array((line + "\r\n").utf8)  // echoed at once, maybe in the middle of a region
      stream?.expectsPrompt = true  // and its prompt after the reply, the shell's, maybe in a region too
      sentWith = nil
      answeredAfter = nil
      sendAtDrawing = (line, after)
    }
    func disarm() {
      // A read whose reply never came (lost, the analyzer gone) or wasn't a sweep's levels: no longer on its way. One
      // answered with them is taken off as it's heard.
      if liveAnswer.map(isNumbers) != true { lock.locked { readsInFlight.removeAll() } }
      sendAtDrawing = nil
      sentWith = nil
      answeredAfter = nil
      liveReply = nil
      liveAnswer = nil
      stream?.expectedEcho = nil
      stream?.expectsPrompt = false
    }
    // However the job ends (a lost reply, the analyzer gone): nothing left to go with a drawing after it.
    defer { disarm() }
    /// A job that gives way (`console`'s `givesWay`), with a click or a value typed for a keypad waiting: it stops at
    /// line `i`, before sending it, and goes no further, the paused way neither.
    func personWaits() -> Bool { givesWayNow && lock.locked { !taps.isEmpty || !typed.isEmpty } }
    func gaveWay(_ i: Int) -> (ConsoleRun, Int?) {
      Self.log.notice("\(lines[i], privacy: .public) and the rest not sent: a click or a value typed came first")
      run.stopped = (i, .busy, "A click on the tinySA came first.")
      return (run, nil)
    }
    /// How long a reply is waited for over the live screen: a few seconds at most for a job that gives way, whose
    /// reply lost among the regions isn't looked for the paused way.
    func replyWait(_ wait: TimeInterval) -> TimeInterval { givesWayNow ? min(wait, 3) : wait }
    /// The line armed ahead (sent with the sweep a waitscan waits for), by its index; and that waitscan's reply (its
    /// place in the run) and how many sweeps it waited for, its times then the read's sweep's (`Sweep`'s t0 and t1 in
    /// the Python client), the read having gone with a later one when the drawing it waited for came in too late.
    var armedAhead: Int?
    var waitedFor: (sent: Int, count: Int)?
    /// Whether the analyzer sweeps, as its `status` says (the shell's own, answered at once, cutting nothing), asked
    /// over the live screen in the quiet between drawings: nil when the answer was lost.
    func sweepsNow() throws -> Bool? {
      _ = try streamUntil(timeout: 2) { shellCanGo || drawingEndless() }
      guard !bursts.drawing else { return nil }
      // A command armed meanwhile (not sent: nothing drawn) set aside for it, then made ready again.
      let armed = (sendAtDrawing, liveReply, stream?.expectedEcho)
      sendAtDrawing = nil
      defer {
        sendAtDrawing = armed.0
        liveReply = armed.1
        liveAnswer = nil
        stream?.expectedEcho = armed.2
      }
      liveReply = LiveReply(command: "status")
      liveAnswer = nil
      try port.write("status\r")
      let answered = try streamUntil(timeout: 3) { liveAnswer != nil }
      let reply = liveAnswer
      guard answered, let reply else { return nil }
      _ = noted("status", reply)
      if reply.localizedCaseInsensitiveContains("paused") { return false }
      return reply.localizedCaseInsensitiveContains("resumed") ? true : nil
    }
    /// Until `done`, the analyzer sweeping as the live screen shows; false when it isn't, or nothing came in `timeout`.
    /// No sweep drawn for a few sweeps' time asks `status`: sweeping (a slow sweep, a setting changed on the analyzer)
    /// is waited for to the end; paused, or a drawing without end, isn't sweeping.
    func waitSweeping(timeout: TimeInterval, since start: Date, _ done: () -> Bool) throws -> Bool {
      let deadline = start.addingTimeInterval(timeout)
      var asked = false
      while true {
        _ = try streamUntil(timeout: max(deadline.timeIntervalSinceNow, 0)) {
          done() || drawingEndless() || (!asked && bursts.quiet(since: start))
        }
        if done() { return true }
        if drawingEndless() || Date() >= deadline { return false }
        // A keypad (or another screen that waits) come up meanwhile: no sweep comes until it closes. The paused way
        // then, where the tinySA refuses at once what its sweep would run.
        if try waits(on: screen) { return false }
        asked = true
        guard try sweepsNow() == true else { return false }
      }
    }
    for (i, line) in lines.enumerated() {
      let word = line.split(separator: " ").first?.lowercased() ?? ""
      if personWaits() { return gaveWay(i) }
      if analyzerPaused { return (run, i) }  // said paused (its `status`): the rest the paused way
      if AnalyzerConsole.waitsForSweeps(line), try waits(on: screen) {
        if refused(i, .keypad, "A keypad is open on the tinySA, so it isn't sweeping. \"\(line)\" wasn't sent.") { break }
        continue
      }
      // `wait` alone, the firmware's own wait for a sweep: the paused way, where the tinySA is asked about a keypad
      // first.
      if AnalyzerConsole.waitsForSweeps(line), word != "waitscan" { return (run, i) }
      if word == "waitscan" {
        // N sweeps from now, each whole once its drawing begins (one being drawn ended before it was asked).
        let count = max(1, Int(line.split(separator: " ").dropFirst().first ?? "1") ?? 1)
        let readAhead =
          i + 1 < lines.count && AnalyzerConsole.runsInTheSweepThread(lines[i + 1])
          && !AnalyzerConsole.waitsForSweeps(lines[i + 1])
        // The live screen's first sweep since it came back, not read yet, its drawing under way with time left for the
        // read after it to go with it, counts as the first: a read asked late (the program slow, the Mac busy) still
        // gets it, rather than the next.
        let underWay = readAhead && bursts.started > lastReadSweep && inTimeDuring(behind: port.waiting())
        let target = bursts.started + count - (underWay ? 1 : 0)
        let t0 = Date()
        // A read after it goes with the sweep it waits for, at the first region of its drawing (or now, that drawing
        // under way).
        if readAhead {
          arm(lines[i + 1], after: target - 1)
          armedAhead = i + 1
          try sendDuringDrawing()
        }
        guard try waitSweeping(timeout: AnalyzerConsole.timeout(for: line), since: t0, { bursts.started >= target })
        else {
          // No sweep drawn: the rest the paused way, this waitscan sent there (it wasn't here), which has it sweep.
          if armedAhead != nil, sentWith == nil { disarm() }
          if sentWith != nil { return (run, i + 1) }  // the read went: its reply lost, it's read again the paused way
          return (run, i)
        }
        let ended = bursts.drawingSince ?? bursts.last?.start ?? Date()
        run.sent.append(ConsoleRun.Sent(command: line, reply: "", t0: t0, t1: ended))
        waitedFor = armedAhead == nil ? nil : (run.sent.count - 1, count)
        readAfter = max(target - 1, lastReadSweep)  // the sweep it waited for is new for a read
        continue
      }
      let reads = word == "data"
      let t0 = Date()
      var with: (sweep: Int, began: Date?, ended: Date?)?
      let waited = armedAhead == i ? waitedFor : nil
      waitedFor = nil
      if AnalyzerConsole.runsInTheSweepThread(line) {
        // For the sweep thread: sent from the parsing as a sweep's drawing begins (for a read, one not read yet), it
        // runs before the next sweep measures anything, so none is cut short, and a read's levels are that sweep's,
        // whole. None begun in time: the rest the paused way, this one sent there.
        if armedAhead != i {
          arm(line, after: reads ? readAfter : bursts.started - 1)
          try sendDuringDrawing()
        }
        armedAhead = nil
        lateLogged = false
        var tries = 0
        while true {
          guard try waitSweeping(timeout: replyWait(30), since: Date(), { sentWith != nil || personWaits() }) else {
            disarm()
            return givesWayNow ? gaveWay(i) : (run, i)
          }
          if sentWith == nil {  // a click came first, this line not sent
            disarm()
            return gaveWay(i)
          }
          with = sentWith
          // Its reply comes once the drawing it went with is over: within a few sweeps' time, or it was lost among
          // the regions. Then once more with the next drawing (the analyzer read it, and reads it again, cutting
          // nothing), and after that the paused way.
          // A sweep's levels are numbers alone: anything else is text taken from among the regions, never a reply to
          // give (seen once on a busy Mac): sent again, as one lost.
          func usable() -> Bool { !reads || liveAnswer.map(isNumbers) == true }
          var came = try streamUntil(
            timeout: replyWait(Self.replyWait(bursts.sweepTime)), { liveAnswer != nil || personWaits() })
          // The drawing it went with still coming (held up: the Mac slow to read it, the analyzer waiting on USB):
          // its reply comes once it's over, so it's waited for, 30 s at most, rather than sent again meanwhile.
          let waitedFrom = Date()
          while !came, !personWaits(), let sweep = with?.sweep, bursts.started == sweep,
            bursts.drawing || lastRegionAt.map({ Date().timeIntervalSince($0) < 1 }) == true,
            Date().timeIntervalSince(waitedFrom) < replyWait(30)
          {
            came = try streamUntil(timeout: 1, { liveAnswer != nil || personWaits() })
          }
          // A click waiting: its reply, which comes after the drawing, isn't waited for (nor sent for again).
          if liveAnswer == nil, personWaits() {
            disarm()
            return gaveWay(i)
          }
          if came, usable() { break }
          if came {
            Self.log.notice("\(line, privacy: .public)'s reply over the live screen wasn't numbers alone: \(Self.shown(self.liveAnswer ?? ""), privacy: .public)")
          }
          tries += 1
          Self.log.notice(
            "No reply to \(line, privacy: .public) over the live screen (try \(tries), sent with sweep \(with?.sweep ?? -1)): its echo \(self.stream?.expectedEcho == nil ? "seen" : "not seen", privacy: .public), \(self.stream?.piecesTaken ?? 0) regions put back whole, \(self.stream?.skipped ?? 0) bytes skipped; text since: \(Self.shown(self.liveReply?.received ?? ""), privacy: .public)"
          )
          guard tries < 2, !givesWayNow, let sweep = with?.sweep else {
            disarm()
            return givesWayNow ? gaveWay(i) : (run, i)
          }
          // Its sweep no longer on its way: sent again, the read gets another (that one unread, and counted so).
          if let read = drawingSweeps[sweep] { lock.locked { _ = readsInFlight.remove(read) } }
          arm(line, after: sweep)
        }
      } else {
        // For the shell, answered at once: sent between sweeps' drawings, its reply not among the regions.
        _ = try streamUntil(timeout: 2) { shellCanGo || drawingEndless() || personWaits() }
        if personWaits() { return gaveWay(i) }
        if drawingEndless() { return givesWayNow ? gaveWay(i) : (run, i) }
        liveReply = LiveReply(command: line)
        liveAnswer = nil
        // A drawing beginning as it's sent may get its echo, in pieces even, and the prompt after its reply.
        stream?.expectedEcho = Array((line + "\r\n").utf8)
        stream?.expectsPrompt = true
        try port.write(line + "\r")
      }
      let answered =
        try liveAnswer != nil
        || streamUntil(timeout: replyWait(AnalyzerConsole.timeout(for: line))) { liveAnswer != nil || personWaits() }
      let reply = liveAnswer
      let cameAfter = answeredAfter
      disarm()
      guard answered, let reply else { return givesWayNow ? gaveWay(i) : (run, i) }
      if reads, !isNumbers(reply) { return (run, i) }  // never given as levels: the paused way
      // Its reply after a later sweep's drawing began than the one it was sent with: it went with that one (the one it
      // was sent with read from what the Mac kept, over already), whose levels these are; the one it was sent with is
      // unread.
      if reads, let sentWith = with, let later = cameAfter, later.sweep > sentWith.sweep {
        Self.log.notice(
          "\(line, privacy: .public) went with sweep \(later.sweep)'s drawing, not \(sentWith.sweep)'s: its reply came after that one began"
        )
        lock.locked { if let read = drawingSweeps[sentWith.sweep] { _ = readsInFlight.remove(read) } }
        with = later
      }
      var sent = ConsoleRun.Sent(command: line, reply: reply, t0: t0, t1: Date())
      // A read gets the sweep it went with: from the drawing before it (its measuring began) to its own.
      if reads, let with {
        sent.t0 = with.began ?? t0
        sent.t1 = with.ended ?? t0
        // The live screen back in the middle of the first sweep's drawing: that drawing began before its first region
        // seen, by what of it was drawn unseen at the fastest rate a recent drawing came (with the live screen off
        // nothing held it up; a busy Mac slow to read stretches the drawings it sees, and their median rate put a `t1`
        // 71 ms early), but not before that sweep, begun as the analyzer resumed at the earliest, could have been
        // measured; its measuring a measuring before that.
        if with.sweep == firstSweep, firstSweepTail, let ended = with.ended, let rate = drawingRates.max() {
          let seen = bursts.started == with.sweep ? burstBytes : burstSizes.last ?? burstBytes
          let whole = firstSweepBytes ?? typicalDrawing ?? seen
          var began = ended.addingTimeInterval(-Double(max(0, whole - seen)) / rate)
          if let measure = knownMeasure, let start = streamStartedAt {
            began = min(ended, max(began, start.addingTimeInterval(measure)))
            sent.t0 = max(start, began.addingTimeInterval(-measure))
          }
          sent.t1 = began
        }
        lastReadSweep = with.sweep
        readAfter = with.sweep
        sent.sweep = with.sweep
        // The waitscan before it, which this read went with: its sweep ended as this one did, and with one sweep
        // waited for, it's this one, from its start.
        if let waited, run.sent.indices.contains(waited.sent) {
          run.sent[waited.sent].t1 = sent.t1
          if waited.count == 1 { run.sent[waited.sent].t0 = sent.t0 }
        }
      }
      run.sent.append(sent)
      if let refusal = AnalyzerConsole.refusal(reply, to: line) {
        if refused(i, refusal.code, refusal.reason) { break }
        continue
      }
      _ = noted(line, reply)
      heard(sent)
    }
    return (run, nil)
  }

  /// A program's read of the live trace's levels (`data 2`), to those who want each sweep's (`onLevels`): when the
  /// sweep was done (its own end over the live screen; the reply's the paused way, the sweep just run), and the span
  /// when the analyzer said it.
  func heard(_ sent: ConsoleRun.Sent) {  // internal for SweepAccountingTests
    guard sent.command.split(separator: " ").map({ $0.lowercased() }) == ["data", "2"] else { return }
    // The sweep it read: the drawing it went with over the live screen, or the latest the paused way.
    let sweep = lock.locked { sent.sweep.flatMap { drawingSweeps[$0] } ?? sweepCount }
    Self.hear(
      sent.reply,
      handOn: { levels in
        let (handlers, span) = lock.locked { (levelsHandlers.map(\.handler), lastSpan?.span) }
        for handler in handlers { handler(levels, sent.t1, span, sweep) }
      },
      mark: { read in
        lock.locked {
          if read {
            sweepsRead.insert(sweep)
            levelsHeardAt = sweepCount
          }
          readsInFlight.remove(sweep)
        }
      })
  }

  /// A read's reply heard: its levels handed on to those who want each sweep's (`handOn`), and only then its sweep
  /// marked read and no longer on its way (`mark`), so that one waiting for the reads on their way (a recording as it
  /// ends) never finds a read arrived whose levels aren't in yet. A reply that isn't a sweep's levels hands nothing on
  /// and marks nothing read.
  static func hear(_ reply: String, handOn: ([Double]) -> Void, mark: (_ read: Bool) -> Void) {
    let levels = LevelHold.levels(reply).flatMap { $0.count > 1 ? $0 : nil }
    if let levels { handOn(levels) }
    mark(levels != nil)
  }

  /// What a program's command, answered, says of the analyzer: paused or sweeping, the span known or not any more.
  /// The sweeps it waited for (`waitscan N`).
  private func noted(_ line: String, _ reply: String) -> Int {
    switch line.split(separator: " ").first?.lowercased() {
    case "pause": analyzerPaused = true
    case "resume": analyzerPaused = false
    case "sweep", "frequencies", "scan", "span", "center", "start", "stop", "points":
      // The span as the analyzer said it (sweep alone), or maybe changed (the rest): known, or not any more.
      let read = line.trimmingCharacters(in: .whitespaces).lowercased() == "sweep" ? SweepRange(reply: reply) : nil
      lock.locked { lastSpan = read.map { ($0, Date()) } }
      if line.lowercased().hasPrefix("scan") { analyzerPaused = true }  // its own sweep, the analyzer left paused
    case _ where AnalyzerConsole.mayChangeSpan(line):
      // A menu's button, another mode, a keypad's value, a preset: the span said before may not hold (read back after
      // the commands), and PAUSE pressed turns pausing over.
      lock.locked { lastSpan = nil }
      if AnalyzerConsole.pressesPause(line) { analyzerPaused.toggle() }
    case "status":  // the analyzer says (a `menu 1` toggled it, say)
      if reply.localizedCaseInsensitiveContains("paused") { analyzerPaused = true }
      if reply.localizedCaseInsensitiveContains("resumed") { analyzerPaused = false }
    case "waitscan":
      // The firmware pauses for it, runs its sweeps, and leaves the analyzer paused: so it's taken to be.
      analyzerPaused = true
      return max(1, Int(line.split(separator: " ").dropFirst().first ?? "1") ?? 1)
    case "wait" where line.split(separator: " ").count == 1: analyzerPaused = true  // a sweep, then paused
    default: break
    }
    return 0
  }

  /// The live screen read (drawn, its frames taken, the window told) until `done` says so; false when `timeout` came
  /// first.
  private func streamUntil(timeout: TimeInterval, _ done: () -> Bool) throws -> Bool {
    guard let port else { throw Failure.noAnswer }
    let deadline = Date().addingTimeInterval(timeout)
    while true {
      bursts.tick(Date())
      drawingEndedNoted()
      if done() { return true }
      if Date() >= deadline { return false }
      try checkYield()
      // A pool a pass: a job reading the live screen runs a while within one turn of the loop.
      try autoreleasepool {
        let watch = GapWatch()
        let bytes = try readStream(port, timeout: 0.01)
        watch.read(bytes.count, drawing: bursts.drawing)
        if !bytes.isEmpty {
          lastData = Date()
          draw(bytes)
        }
        watch.parsed()
        if dirty, Date().timeIntervalSince(lastFrame) >= 1.0 / 25 { publishFrame() }
        recordFrameWhenDrawn()
        #if DEBUG
          holdUpIfAsked()
        #endif
      }
    }
  }

  #if DEBUG
    /// TINYSA_SCREEN_HOLD_UP="SECONDS,EVERY" (debug builds, for live-check.py): the reading thread held up SECONDS at
    /// the end of a pass that parsed part of a drawing a read went with, on each drawing whose number EVERY divides: a
    /// Mac that stops running it just then, the analyzer drawing on into its USB driver meanwhile, the rest read back
    /// from that backlog after the next pass's tick.
    private static let holdUp: (seconds: TimeInterval, every: Int)? = {
      guard let text = ProcessInfo.processInfo.environment["TINYSA_SCREEN_HOLD_UP"] else { return nil }
      let parts = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
      guard let seconds = parts.first, seconds > 0 else { return nil }
      return (seconds, max(1, Int(parts.count > 1 ? parts[1] : 1)))
    }()
    private var heldUpDrawing = -1

    /// TINYSA_SCREEN_LATE_SEND="SECONDS,EVERY" (debug builds, for live-check.py): the reading thread held up SECONDS
    /// between deciding to send a read with a drawing and writing it, on each drawing whose number EVERY divides: a Mac
    /// that stops running it just then, the read reaching the analyzer in a later sweep.
    private static let lateSend: (seconds: TimeInterval, every: Int)? = {
      guard let text = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LATE_SEND"] else { return nil }
      let parts = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
      guard let seconds = parts.first, seconds > 0 else { return nil }
      return (seconds, max(1, Int(parts.count > 1 ? parts[1] : 1)))
    }()

    /// TINYSA_SCREEN_LATE_RELEASE=SECONDS (debug builds, for live-check.py): the reading thread held up SECONDS right
    /// after writing each release: a Mac that stops running it just then, the copy not read again before a value typed
    /// for the keypad is due.
    private static let lateRelease: TimeInterval? = {
      guard let text = ProcessInfo.processInfo.environment["TINYSA_SCREEN_LATE_RELEASE"], let seconds = Double(text),
        seconds > 0
      else { return nil }
      return seconds
    }()

    private func lateReleaseIfAsked() {
      guard let seconds = Self.lateRelease else { return }
      Self.log.notice(
        "held up \(seconds, format: .fixed(precision: 2)) s after a release (TINYSA_SCREEN_LATE_RELEASE)")
      Thread.sleep(forTimeInterval: seconds)
    }

    private func lateSendIfAsked() {
      guard let late = Self.lateSend, bursts.started % late.every == 0 else { return }
      Self.log.notice(
        "held up \(late.seconds, format: .fixed(precision: 2)) s before sending a read with drawing \(self.bursts.started) (TINYSA_SCREEN_LATE_SEND)")
      Thread.sleep(forTimeInterval: late.seconds)
    }

    private func holdUpIfAsked() {
      guard let holdUp = Self.holdUp, bursts.drawing, let with = sentWith, with.sweep == bursts.started,
        heldUpDrawing != bursts.started, bursts.started % holdUp.every == 0
      else { return }
      heldUpDrawing = bursts.started
      Self.log.notice(
        "held up \(holdUp.seconds, format: .fixed(precision: 2)) s in the middle of drawing \(self.bursts.started) (TINYSA_SCREEN_HOLD_UP)")
      Thread.sleep(forTimeInterval: holdUp.seconds)
    }
  #endif

  /// The live screen on again from quiet: a whole capture first (`resumeStream`).
  private func goLive() throws {
    mode = .stream
    try resumeStream()  // falls back to polling without the live screen
  }

  /// In quiet: a picture if it's time (`pictureRate`): after so many sweeps a program ran, or so many seconds.
  private func pictureIfDue(swept: Int) throws {
    sweepsSincePicture += swept
    let rate = pictureRate
    let bySweeps = rate.sweeps > 0 && sweepsSincePicture >= rate.sweeps
    let byTime = rate.seconds > 0 && Date().timeIntervalSince(lastPicture) >= rate.seconds
    if bySweeps || byTime { try takePicture() }
  }

  /// Into quiet: a picture of where it stopped when the analyzer is paused (nothing to cut). Sweeping, a capture would
  /// break off the sweep under way, and the copy is the live screen as it came a moment ago: kept as it is.
  private func pictureIfPaused() throws {
    if analyzerPaused { try takePicture() }
  }

  /// A whole capture onto the copy, as a frame: the window's picture (and a GIF's) when there's no live screen.
  private func takePicture() throws {
    guard let screen else { return }
    let started = Date()
    try Capture.apply(capture(screen.size), to: screen)
    copyStaleUntil = nil  // the copy whole again
    lastPicture = Date()
    sweepsSincePicture = 0
    lock.locked { pictureCost = lastPicture.timeIntervalSince(started) }
    dirty = true
    recordFrame()
  }

  /// The analyzer's screen now, captured whole (the live screen paused for it), onto the copy the window shows.
  private func captureNow(atOnce: Bool = false, noDrawing: Bool = false) throws -> Snapshot {
    guard let screen else { throw Failure.noAnswer }
    switch mode {
    case .stream:
      // The screen as last seen draws no sweeps (a keypad, the file browser, a form), the live screen on or held off
      // after a job: no drawing comes to capture with, so the paused way at once (waiting for one took 8 s, Escape
      // 13 s). With a keypad open no sweep is under way; elsewhere a sweep may be cut, which nothing draws or reads.
      if noDrawing || !state(of: screen).drawsSweeps {
        try capturePaused(screen)
        return screen.snapshot()
      }
      // The screen as the work before left it: captured as the next drawing begins, so it runs between two sweeps
      // (the live screen off first, the capture going with its second drawing after it comes on again).
      if streamOff {
        try resumeStream()
      } else {
        armCapture(after: bursts.started)
      }
      // Two drawings at most (the live screen's first one is no capture's), and the capture's own bytes. `atOnce`
      // (Escape after a touch), a moment and a half: what a touch leaves may give no drawing a capture can go with for
      // seconds (8 after the file browser's X, as measured).
      let wait = atOnce ? Self.atOnceWait : 2 * Self.replyWait(bursts.sweepTime ?? knownSweepTime) + 2
      let came = try streamUntil(timeout: wait) { captures.came }
      if !came {
        // No drawing in time (the analyzer paused, a keypad open: no sweep under way to cut): the paused way.
        try capturePaused(screen)
      }
    case .quiet:
      try takePicture()
    case .poll:
      try Capture.apply(capture(screen.size), to: screen)
      copyStaleUntil = nil  // the copy whole again
      changed()
    }
    return screen.snapshot()
  }

  /// How long a capture asked `atOnce` waits for a drawing to go with before it goes the paused way.
  static let atOnceWait: TimeInterval = 1.5

  /// The paused way: the live screen off, a capture, the live screen on again soon. A capture already sent with a
  /// drawing (armed as the live screen came back on after a job), its screen on the way, is waited for instead (2 s at
  /// most): a second sent now, or that one's screen no longer looked for, garbles a reply, and the session starts over
  /// (as Escape did after each touch). One armed and not yet sent is taken back.
  private func capturePaused(_ screen: Framebuffer) throws {
    if captures.dueAfter == nil, stream?.expectsCapture == true, try streamUntil(timeout: 2, { captures.came }) {
      return
    }
    captures.takeBack()
    stream?.expectsCapture = false
    try pauseStream()
    try Capture.apply(capture(screen.size), to: screen)
    copyStaleUntil = nil  // the copy whole again
    changed()
    try holdStream()
  }

  /// Whether the tinySA says a keypad is open, asked with the console free (the live screen off): `sweep` alone, a
  /// command for its sweep thread, which the firmware answers "keypad active" at once while one is, before anything
  /// else (v1.4-345, main.c VNAShell_executeLine), and otherwise with its span. Nil when it didn't answer (another
  /// screen that waits holds it 20 s, then "Command timeout").
  private func keypadOpen() throws -> Bool? {
    let t0 = Date()
    do {
      let reply = try command("sweep", timeout: AnalyzerConsole.timeout(for: "sweep"))
        .replacingOccurrences(of: "\r", with: "")
      if AnalyzerConsole.refusal(reply, to: "sweep")?.code == .keypad {
        Self.log.notice("a keypad open on the tinySA, though not on the copy: a wait for its sweep not sent")
        return true
      }
      _ = noted("sweep", reply)  // its span, known
      return false
    } catch Failure.noAnswer {
      try findPrompt(sent: t0)
      return nil
    }
  }

  /// After a reply that never came: what's pending dropped, a return, and the prompt waited for (5 s); without one the
  /// analyzer is taken for gone. After a command `sent` to the firmware's sweep, the prompt is waited for as long as
  /// the firmware holds the command (`firmwareGivesUp` after it was sent, and a moment): while its sweep takes none
  /// (a screen that waits for a touch), its shell holds the command, deaf to what's typed meanwhile, then gives it up
  /// with "Command timeout" and no prompt, and runs what was typed: this return among it. A reply that comes late
  /// after all (the screen closed first) is let pass, so its prompt isn't taken for the next command's.
  private func findPrompt(sent: Date? = nil) throws {
    guard let port else { throw Failure.noAnswer }
    pending.removeAll()
    try port.write("\r")
    let held = sent.map { $0.addingTimeInterval(Self.firmwareGivesUp + 2).timeIntervalSinceNow } ?? 0
    _ = try readUntil(Self.prompt, timeout: max(5, held))
    _ = try readFor(0.2)
    pending.removeAll()
  }

  /// How long the firmware's shell holds a command for its sweep before giving it up with "Command timeout" (four
  /// waits of 5 s: main.c, `VNAShell_executeLine`).
  static let firmwareGivesUp: TimeInterval = 20

  /// Whether the console answers again after a command with no answer, the firmware given its time to give the
  /// command up (`findPrompt`): false when it doesn't (the analyzer gone).
  private func consoleAnswersAgain() throws -> Bool {
    do {
      try findPrompt(sent: lastCommandAt)
      return true
    } catch Failure.noAnswer {
      return false
    }
  }

  /// When the latest command was written (`command`).
  private var lastCommandAt = Date.distantPast

  /// The span before, then set to `target` and read back.
  private func changeSweep(_ target: SweepRange?) throws -> SweepChange {
    if mode == .stream { try pauseStream() }
    let before = try readSweep()
    var after = before
    let lines = target?.commands(from: before) ?? []
    if !lines.isEmpty {
      bursts.settingsChanged()
      drawingsChanged()
      measureGaps.removeAll()
      for line in lines { _ = try command(line) }
      after = try readSweep()
    }
    if mode == .stream {
      try resumeStream()
    } else {
      changed()
    }
    if (after.start, after.stop) != (before.start, before.stop) { spanSet?(after) }
    return SweepChange(before: before, after: after)
  }

  /// `changeSweep`, and a span the analyzer can't take refused: it sets the nearest it can without a word (a span above
  /// 900 MHz became zero span at 900 MHz with ENABLE ULTRA off on a tinySA Ultra+, v1.4-345), so the span before is
  /// put back and the reason given.
  private func sweepOrRefuse(_ target: SweepRange?) throws -> Result<SweepChange, AnalyzerError> {
    let change = try changeSweep(target)
    guard let target, !change.after.matches(target), !change.after.matches(change.before) else {
      return .success(change)
    }
    let back = try changeSweep(change.before)
    return .failure(.failed(Self.spanRefused(target, set: change.after, kept: back.after)))
  }

  /// What a span refused says: what was asked, what the analyzer would have set, and the span kept. A stop the
  /// analyzer brought down under 1 GHz is its range without ULTRA (900 MHz on a tinySA Ultra).
  static func spanRefused(_ asked: SweepRange, set: SweepRange, kept: SweepRange) -> String {
    if asked.stop > set.stop, set.stop < 1_000_000_000 {
      return "The tinySA can't sweep \(asked.label): with ENABLE ULTRA off it stops at \(Frequency.format(set.stop)). "
        + "Turn on CONFIG › MORE › ENABLE ULTRA on the tinySA. The span stays \(kept.label)."
    }
    return "The tinySA can't sweep \(asked.label): it would sweep \(set.label). The span stays \(kept.label)."
  }

  /// Told when the session set another span (the Band menu, Custom Span, a program's `sweep`), on the session's
  /// thread: the screen's labels change with it, for the peak hold to read at once (`PeakHold.readLabelsSoon`).
  public var spanSet: ((SweepRange) -> Void)?

  private func readSweep() throws -> SweepRange {
    let reply = try command("sweep")
    guard let range = SweepRange(reply: reply) else { throw Failure.unexpected("sweep: \(reply)") }
    lock.locked { lastSpan = (range, Date()) }
    return range
  }

  /// Whether this connection's firmware has the live screen, once known: the 0.3 s look for "refresh?" is made once.
  private var streamWorks: Bool?

  /// Turns the live screen on: false on firmware without it ("refresh?").
  private func startStream() throws -> Bool {
    guard let port, let screen else { return false }
    pending.removeAll()
    let now = Date()
    // The drawings' sizes kept over a short while off (a holder's quiet bracket), learned afresh after a longer one.
    if streamOffAt.map({ now.timeIntervalSince($0) > 10 }) ?? true { drawingsChanged() } else { burstBytes = 0 }
    let known = [captureEnded, sweepRestartedAt].compactMap { $0 }.filter { now.timeIntervalSince($0) < 2 }.max()
    streamStartedAt = known ?? now
    sweepStartKnown = known != nil
    refreshOnAt = now
    sweepBeganBeforeOn = [captureEnded, sweepRestartedAt, bursts.last?.end].compactMap { $0 }.max()
    try port.write("refresh on\r")
    if streamWorks != true {
      let reply = try readFor(0.3)
      if String(decoding: reply, as: UTF8.self).contains("refresh?") {
        pending.removeAll()
        streamWorks = false
        return false
      }
      streamWorks = true
    }
    stream = ScreenStream(size: screen.size)
    knownSweepTime = bursts.sweepTime ?? knownSweepTime
    bursts = Bursts()
    partialBurst = bursts.started + 1  // the first drawing from now on (the count starts over here)
    firstDrawing = bursts.started + 1
    firstTooSoon = false
    firstSweepBegan = nil
    firstSweep = nil
    firstSweepTail = false
    drawingOver = bursts.started
    drawingOpened = nil
    answeredAfter = nil
    streamReadAt = Date()  // nothing came before it: the reading thread away from now on, if at all
    awayBeforeRead = 0
    lastAway = nil
    drawingSweeps = [:]
    drawingsEnded = 0
    captures.takeBack()  // one due goes with this stream's drawings, armed afresh
    lastReadSweep = -1
    // Found only where the screen shows the graph (or a menu beside it): the file browser's buttons and the name
    // keyboard's keys read as a grid from x = 0, and a live screen started over them never saw a sweep's drawing begin
    // at that first cell, so a capture waiting for one waited its time out (8 s; Escape after the browser's X took 10
    // to 13 s), and the edge was kept as the one last found.
    let snapshot = screen.snapshot()
    let found = Self.graphLeftShown(on: snapshot)
    graphLeft = Self.graphLeft(
      found: found, last: graphLeftFound, width: screen.size.width, tinySA: instrument == .tinySA)
    if let found { graphLeftFound = found }
    skippedSeen = 0
    lastData = Date()
    probeSent = nil
    recentText = ""
    let early = pending
    pending.removeAll()
    draw(early)  // regions may have come with the reply
    return true
  }

  /// A command's reply: the text after its echo, up to the prompt.
  private func command(_ line: String, timeout: TimeInterval = 3) throws -> String {
    guard let port else { throw Failure.noAnswer }
    pending.removeAll()
    lastCommandAt = Date()
    if AnalyzerConsole.setsAttenuation(line) { floorMoves(for: Self.floorSettlesAfterSetting) }
    try port.write(line + "\r")
    let end = try readUntil(Self.prompt, timeout: timeout, gaveUp: true)
    // A sweep-thread command breaks off the sweep under way, and the analyzer sweeps afresh once it's done.
    if AnalyzerConsole.runsInTheSweepThread(line) { sweepRestartedAt = Date() }
    var reply = String(decoding: pending[0..<(end - Self.prompt.count)], as: UTF8.self)
    pending.removeFirst(end)
    if reply.hasPrefix(line) { reply = String(reply.dropFirst(line.count)) }
    return reply.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// The screen (`capture rle`): its bytes read by their length, since the prompt's bytes can occur inside them.
  private func capture(_ size: ScreenSize) throws -> Data {
    guard let port else { throw Failure.noAnswer }
    let echo = Array("capture rle\r\n".utf8)
    pending.removeAll()
    let asked = Date()
    try port.write("capture rle\r")
    let deadline = Date() + 10
    var length: Int?
    while true {
      // An echo or a prompt left before it (a touch's, written as the live screen went off) passed over.
      if !pending.starts(with: echo), let at = pending.firstRange(of: echo)?.lowerBound, at <= Self.strayBeforeCapture {
        pending.removeFirst(at)
      }
      if pending.count >= echo.count {
        guard pending.starts(with: echo) || pending.count <= Self.strayBeforeCapture + echo.count else {
          throw Failure.unexpected("capture")
        }
        if pending.starts(with: echo) {
          let body = pending[echo.count...]
          if length == nil { length = Capture.length(of: body, size: size) }
          if let length, body.count >= length + Self.prompt.count { break }
        }
      }
      guard Date() < deadline else { throw Failure.noAnswer }
      try checkYield()
      pending += try port.read(timeout: 0.1)
    }
    captureEnded = Date()
    copiedAt = asked  // the screen as it was when asked, or later
    let data = Data(pending[echo.count..<(echo.count + length!)])
    pending.removeAll()
    return data
  }

  /// The most text taken for an echo or a prompt left before a capture's echo.
  static let strayBeforeCapture = 256

  /// What the firmware's shell says as it gives a command up, its sweep not having taken it in 20 s; no prompt after.
  static let commandTimeout = Array("Command timeout".utf8)

  /// Reads into `pending` until it holds `marker`: the index just past it. `gaveUp`: no answer at once when the
  /// firmware says it gave the command up ("Command timeout", no prompt after it), however long the wait still is.
  private func readUntil(_ marker: [UInt8], timeout: TimeInterval, gaveUp: Bool = false) throws -> Int {
    guard let port else { throw Failure.noAnswer }
    let deadline = Date() + timeout
    while true {
      if let found = pending.firstRange(of: marker) { return found.upperBound }
      if gaveUp, pending.count >= Self.commandTimeout.count, pending.firstRange(of: Self.commandTimeout) != nil {
        throw Failure.noAnswer
      }
      guard Date() < deadline else { throw Failure.noAnswer }
      try checkYield()
      pending += try port.read(timeout: 0.05)
    }
  }

  /// Throws `interrupted` when the app is quitting or another program asked for the analyzer (looked at every quarter
  /// second), so a long wait (a slow sweep, a capture) doesn't hold the analyzer from it.
  private func checkYield() throws {
    // Letting go already (`letGo`): its own commands wait for their replies, each within its own time.
    if lettingGo { return }
    if isStopping { throw Failure.interrupted }
    let now = Date()
    if !yieldAsked, now.timeIntervalSince(lastYieldCheck) >= 0.25 {
      lastYieldCheck = now
      #if !STORE_EDITION
        yieldAsked = (BorrowRequest.current() != nil && !keepsAnalyzer) || FeedState.current().map { !lentToUs($0) } == true
      #endif
    }
    if yieldAsked { throw Failure.interrupted }
  }

  /// Waits, ready to let go if asked meanwhile.
  private func waitWithoutReading(_ seconds: TimeInterval) throws {
    let deadline = Date() + seconds
    while Date() < deadline {
      try checkYield()
      Thread.sleep(forTimeInterval: 0.05)
    }
  }

  /// Everything that comes within `seconds` (also kept in `pending`).
  private func readFor(_ seconds: TimeInterval) throws -> [UInt8] {
    guard let port else { throw Failure.noAnswer }
    let deadline = Date() + seconds
    var got: [UInt8] = []
    while Date() < deadline {
      let bytes = try port.read(timeout: 0.05)
      got += bytes
      pending += bytes
    }
    return got
  }

  /// While the session holds the analyzer: an activity that keeps the Mac from slowing the app down for it (App Nap)
  /// when its window can't be seen, latency-critical so that its threads keep their priority. Without it, 30 s after it
  /// started, with its window covered (the display asleep, the screen locked), macOS held the app's CPU down
  /// (RunningBoard's App Nap state "cpu:Y"), all its threads at priority 20: under busy loops at 31 the reading stopped
  /// for tenths of a second at a time, the analyzer filling the Mac's USB buffer meanwhile. The app's own activity
  /// (user initiated, for its whole life) didn't keep that off; latency-critical does.
  private func holdingAnalyzer(_ holding: Bool) {
    if holding, holdingActivity == nil {
      holdingActivity = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Reading the tinySA's live screen")
      Self.log.notice("the analyzer held: the Mac told not to slow this app down (latency critical)")
    } else if !holding, let activity = holdingActivity {
      ProcessInfo.processInfo.endActivity(activity)
      holdingActivity = nil
      Self.log.notice("the analyzer let go: latency-critical activity over")
    }
  }
  private var holdingActivity: NSObjectProtocol?

  /// Called as the session lets go of the analyzer (quitting, lending it to another program, the analyzer gone), on
  /// the session's thread with its live screen off: `send` sends a console command and says whether it was answered.
  /// The reference level hold puts AUTO back on with it.
  public var beforeLetGo: (@Sendable (_ send: (String) -> Bool) -> Void)?

  /// Lets go of the analyzer as it should: its live screen off (or its own sweeping back on, after polling), commands
  /// to leave it as it was (`beforeLetGo`), then the port closed.
  private func letGo() {
    guard let port else { return }
    // Its commands are answered before the port closes: quitting or lending, nothing breaks off their waits (measured
    // on a tinySA Ultra+ with v1.4-345: written and left at once, the reference level stayed set by hand after a quit).
    lettingGo = true
    defer { lettingGo = false }
    publishControllable(false)
    if let held = touchHeld {
      try? port.write("release \(held.x) \(held.y)\r")
      touchHeld = nil
      touchedAt = nil
    }
    let began = Date()
    switch mode {
    case .stream:
      // A drawing under way read to its end first (the port quiet for a moment): `refresh off` written in the middle of
      // one loses its echo (firmware v1.4-333), and the wait below then ran out its whole second, as a quit did whenever
      // it came during a drawing (1.2 s to let go, where 0.2 s between drawings). The port says whether one is under
      // way, not `bursts`, which the stream stopped being read for as the stop was asked. Nothing in the first 40 ms:
      // none is. Half a second at most: drawings that follow one another with no moment between them (a fast sweep)
      // never end it, and the wait for the echo keeps half a second of its own, the drawing under way fed through the
      // stream meanwhile, so nothing is taken for the prompt or a reply. Both end within the one second the echo had.
      if stream != nil {
        var lastBytes: Date?
        while Date().timeIntervalSince(began) < 0.5 {
          guard let bytes = try? port.read(timeout: 0.02) else { break }
          if !bytes.isEmpty {
            lastBytes = Date()
            stream?.feed(bytes) { _ in }
          } else if let lastBytes, Date().timeIntervalSince(lastBytes) >= Bursts.gap {
            break
          } else if lastBytes == nil, Date().timeIntervalSince(began) >= 0.04 {
            break
          }
        }
      }
      let drained = Date().timeIntervalSince(began)
      if stream != nil, (try? port.write("refresh off\r")) != nil {
        // Regions still on their way, then the echo: wait for it so nothing is cut off mid-region. A drawing begun as
        // the command was written takes the rest of its echo (a bench quit read 50 ms of quiet, wrote it, and waited
        // out the second): once something came after the write and the port has been quiet for a moment since, that
        // drawing is over, and the command ran all the same.
        let deadline = max(began + 1, Date() + 0.5)
        var seen = ""
        var lastBytes: Date?
        var drawingOver = false
        while Date() < deadline, !seen.contains("refresh off") {
          guard let bytes = try? port.read(timeout: 0.02) else { break }
          guard !bytes.isEmpty else {
            if let lastBytes, Date().timeIntervalSince(lastBytes) >= Bursts.gap {
              drawingOver = true
              break
            }
            continue
          }
          lastBytes = Date()
          stream?.feed(bytes) { event in
            if case let .text(text) = event { seen += text }
          }
        }
        let echoed = seen.contains("refresh off")
        let off = Date().timeIntervalSince(began)
        // The console lined up (a fresh prompt for an empty line): the prompt after `refresh off`, which comes after a
        // drawing under way, read before anything else is sent, so each command below gets its own reply.
        try? findPrompt()
        Self.log.notice(
          "Letting go of the tinySA: the live screen off in \(Int(off * 1000)) ms (\(Int(drained * 1000)) ms for a drawing under way, \(echoed ? "its echo read" : drawingOver ? "no echo, a drawing then over" : lastBytes == nil ? "nothing came" : "no echo by the deadline", privacy: .public)), the console lined up in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
      }
    case .poll:
      if instrument == .tinySA { restartIfPaused() }  // its sweeping, paused by waitscan, back on
    case .quiet:
      if analyzerPaused { restartIfPaused() }  // left paused by a program: sweeping again for whoever has it next
    }
    // Taken only when answered without a refusal (a keypad open refuses most): one refused is left as it was.
    beforeLetGo?({ line in
      guard let reply = try? self.command(line, timeout: 2) else { return false }
      return AnalyzerConsole.refusal(reply, to: line) == nil
    })
    Self.log.notice("Letting go of the tinySA: done in \(Int(Date().timeIntervalSince(began) * 1000)) ms")
    dropPort()
  }

  /// A paused tinySA sweeping again with its traces kept: `menu 1` (the top menu's PAUSE, a toggle; it closes a menu
  /// first, and a keypad refuses it) only once `status` says Paused. `resume` would start the max holds, minimum
  /// holds and averages over.
  private func restartIfPaused() {
    guard let status = try? command("status", timeout: 2), status.localizedCaseInsensitiveContains("paused") else {
      analyzerPaused = false
      return
    }
    _ = try? command("menu 1", timeout: 3)
    analyzerPaused = (try? command("status", timeout: 2))?.localizedCaseInsensitiveContains("paused") ?? true
  }

  private func dropPort() {
    port?.close()
    port = nil
    holdingAnalyzer(false)
    lock.locked {
      connected = nil
      lastSpan = nil
      readsInFlight.removeAll()  // none answers now
    }
    stream = nil
    screen = nil
    pending.removeAll()
    dirty = false
    frameDue = nil
    touchHeld = nil
    touchedAt = nil
    releasedAt = nil
    copiedAt = nil
    lock.locked { taps.removeAll() }  // clicks made while letting go aren't replayed on the next connection
    dropTyped()
  }

  /// A tinySA Ultra (the original tinySA's USB name is "tinySA", the Ultra's "tinySA4").
  private static func isUltra(_ device: Device) -> Bool {
    device.instrument == .tinySA && device.product.lowercased() != "tinysa"
  }

  #if !STORE_EDITION
    // MARK: Feeding

    /// Whether `feed` has lent the analyzer to this app, which asked for it.
    private func lentToUs(_ feed: FeedState) -> Bool { borrowAsked != nil && feed.lentToUs }

    /// While a feeder has the analyzer: work waiting for it (a span, markers) asks to borrow it, as any program does, and
    /// waits for the feeder to lend it; work that can't be done that way is given up, with why.
    private func borrow(from feed: FeedState, now: Date) {
      let name = feed.name ?? "Another program"
      if let asked = borrowAsked {
        if borrowRan || lock.locked({ jobs.isEmpty }) {
          endBorrow()  // done (the feeder has the analyzer again already), or the work was taken back
          return
        }
        if now.timeIntervalSince(asked) > Self.lendWait {
          endBorrow()
          // A feeder that has never lent (one written before lending was asked of feeders): not asked again for a
          // while, so spans and the analyzer's markers say so at once rather than wait for it each time. One that has
          // lent before was only slow this time.
          if let pid = feed.pid, !lenders.contains(pid) {
            notLending = pid
            notLendingSince = now
            refused.insert(pid)
            // Told before the work hears why, so the window knows the feeder doesn't lend as it does.
            if var status = lastStatus, status.feeder != nil {
              status.lends = false
              status.borrowable = false
              publish(status)
            }
            failJobs("\(name) didn't lend the tinySA within \(Int(Self.lendWait)) seconds. It doesn't lend it to other programs.")
          } else {
            failJobs("\(name) didn't lend the tinySA within \(Int(Self.lendWait)) seconds. Try again.")
          }
        }
        return
      }
      failOwnOnly()
      guard !lock.locked({ jobs.isEmpty }) else {
        queuedAt = nil
        return
      }
      let queued = queuedAt ?? now
      queuedAt = queued
      switch feed.state {
      case "holding" where notLending != nil && notLending == feed.pid:
        queuedAt = nil
        failJobs("\(name) is using the tinySA and doesn't lend it. Make the change in that program.")
      // Lent to this app a moment ago and not taken back yet: asked again, it stays lent.
      case "holding" where hasUltra(now), "lent" where feed.lentToUs && hasUltra(now):
        if let other = BorrowRequest.current() {
          // Another program's request stands (a recording handing the analyzer over, say): it goes first.
          if now.timeIntervalSince(queued) > Self.lendWait {
            queuedAt = nil
            failJobs("\(other.name) is using the tinySA. Try again when it's done.")
          }
          return
        }
        let held = feederPorts(feed)  // looked at before it's asked: it may let go of the port at once
        if held?.original == true {
          // The one it has open is an original tinySA (an idle Ultra beside it isn't the analyzer whose pictures show).
          queuedAt = nil
          failJobs("Spans and markers need a tinySA Ultra. \(name) is using an original tinySA.")
          return
        }
        if OwnBorrow.ask() {
          borrowAsked = now
          borrowRan = false
          queuedAt = nil
          if let held { borrowPorts = held.ultras }
        } else if now.timeIntervalSince(queued) > Self.lendWait {
          // Another program's note on its way, or the file can't be made: tried again until the wait is up.
          queuedAt = nil
          failJobs("Couldn't ask \(name) for the tinySA. Try again.")
        }
      case "holding":
        queuedAt = nil
        failJobs("Spans and markers need a tinySA Ultra.")
      case "lent":
        queuedAt = nil
        failJobs("\(name) has lent the tinySA to \(feed.program ?? "another program"). Try again when it's back.")
      case "waiting":
        queuedAt = nil
        failJobs("\(name) is waiting for the tinySA. Check that it's switched on and connected by USB.")
      default:
        queuedAt = nil
        failJobs("\(name) is using the tinySA.")
      }
    }

    /// This app's borrow over: its request gone, so the feeder takes the analyzer back.
    private func endBorrow() {
      OwnBorrow.end()
      if borrowAsked != nil { borrowEnded = Date() }
      borrowAsked = nil
      borrowRan = false
      borrowShowUntil = .distantPast
    }

    /// Whether this app's borrow ended within the last `seconds`: the feeder is taking the analyzer back.
    private func justBorrowed(within seconds: TimeInterval = 15) -> Bool {
      Date().timeIntervalSince(borrowEnded) < seconds
    }

    /// Whether a tinySA Ultra is on USB (its span can be set; the original tinySA has two inputs a span can't choose), and
    /// with an original one there too, the one the feeder has open: looked at every few seconds.
    private func hasUltra(_ now: Date) -> Bool {
      if now.timeIntervalSince(ultraChecked) >= 5 {
        ultraChecked = now
        let tinySAs = devices().filter { $0.instrument == .tinySA }
        let ultras = tinySAs.filter(Self.isUltra)
        if ultras.isEmpty || ultras.count == tinySAs.count {
          ultraOnUSB = !ultras.isEmpty  // none, or only Ultras: whichever the feeder has is one
        } else {
          // An original tinySA on USB too: the feeder's is an Ultra unless the original is the one open (an idle Ultra
          // beside it isn't the feeder's, nor a span set there the one it shows). Neither seen open: as before.
          let open = Set(tinySAs.filter { !(portUsers($0.path) ?? []).isEmpty }.map(\.path))
          ultraOnUSB = ultras.contains { open.contains($0.path) } || !tinySAs.contains { open.contains($0.path) }
        }
      }
      return ultraOnUSB
    }

    /// The analyzer a feeder holds: the tinySA Ultras whose ports another program has open, looked at before it's asked
    /// for the analyzer (it may let go of the port at once); nil while it has lent it to this app already (the ports
    /// from before stand).
    private func feederPorts(_ feed: FeedState) -> (ultras: Set<String>, original: Bool)? {
      guard feed.state == "holding" else { return nil }
      let tinySAs = devices().filter { $0.instrument == .tinySA }
      let open = Set(tinySAs.filter { !(portUsers($0.path) ?? []).isEmpty }.map(\.path))
      let ultras = Set(tinySAs.filter { Self.isUltra($0) && open.contains($0.path) }.map(\.path))
      // `original`: an original tinySA's port is the one open, no Ultra's.
      return (ultras, ultras.isEmpty && !open.isEmpty)
    }

    /// Whether taps go to the feeder from now on. A touch it was given is released when they stop going there (the
    /// analyzer waits for the release, its sweep stopped).
    private func passTaps(_ on: Bool) {
      lock.locked {
        if !on, let held = feedTouch {
          FeedTaps.add("release \(held.x) \(held.y)", at: max(Date(), (feedTouchAt ?? .distantPast) + Self.shortestTouch))
          feedTouch = nil
          feedTouchAt = nil
        }
        feedTaps = on
      }
    }

    private func showFeed(_ feed: FeedState, taps: Bool) {
      // A new picture is taken and shown after the status it came with is told (what the feeder said of its markers,
      // whether it lends), so the picture is judged with it.
      var taken: (snapshot: Snapshot, date: Date)?
      var shown: CGImage?
      if let (image, date) = FeedState.picture(newerThan: feedPicture) {
        // The time spent on the keypad isn't the feeder's pace, nor the gap while this app borrowed the analyzer.
        if let previous = feedPicture, !feedKeypad, date > previous, date.timeIntervalSince(previous) < 60,
          previous > borrowEnded || borrowEnded.timeIntervalSince(previous) > 60
        {
          let interval = date.timeIntervalSince(previous)
          feedInterval = feedInterval == 0 ? interval : 0.7 * feedInterval + 0.3 * interval
        }
        feedPicture = date
        // A picture older than a live one can be (left on the disk by an earlier run) is shown, as the window does with
        // its note, but not recorded as if it were live.
        let live = Date().timeIntervalSince(date) < max(6, 3 * feedInterval)
        let snapshot = Snapshot(image)
        feedKeypad = live && snapshot.map { ScreenState.of($0).isKeypad } == true
        if live, let snapshot { taken = (snapshot, date) }
        shown = image
      }
      let name = feed.name ?? "another program"
      let note: String?
      var why = "feeder-quiet"
      switch feed.state {
      case "lent" where feed.lentToUs && justBorrowed():
        note = nil  // back from this app in a moment: the screen shown last stays meanwhile
      case "lent":
        note = "\(feed.program ?? "Another program") is using the tinySA. Its screen appears here when that program is done."
        why = "lent"
      case "waiting":
        note = "Waiting for the tinySA. Check that it's switched on and connected by USB."
        why = "usb"
      default:
        if let feedPicture, feedKeypad || Date().timeIntervalSince(feedPicture) < max(6, 3 * feedInterval) {
          note = nil
        } else if justBorrowed(), (feedPicture ?? .distantPast) < borrowEnded {
          note = nil  // the feeder holding again, its first picture since this app's borrow on its way
        } else if let feedPicture {
          note = "No new picture from \(name) since \(feedPicture.formatted(date: .omitted, time: .standard))."
        } else {
          note = "Waiting for a picture from \(name)…"
        }
      }
      // A feeder says what it did with the markers only while it holds the analyzer: through a lend to this app (a span
      // set, say) the last word stands, so the Peaks menu doesn't change meanwhile.
      if feed.state == "holding" || !feed.lentToUs { feedMarkers = feed.markers }
      if feed.lentToUs, let pid = feed.pid {
        lenders.insert(pid)
        refused.remove(pid)
      }
      // It lends after all, another program feeds, or a minute has gone by: asked again next time.
      if feed.lentToUs || (notLending != nil && notLending != feed.pid) || Date().timeIntervalSince(notLendingSince) > 60 {
        notLending = nil
      }
      let lends = !(feed.pid.map { refused.contains($0) } ?? false)
      publish(
        Status(
          source: "Pictures from \(name)", note: note, why: why, controllable: taps, feeder: name,
          borrowable: notLending == nil && hasUltra(Date()) && (feed.state == "holding" || feed.lentToUs),
          feederMarkers: feedMarkers,
          lends: lends))
      if let taken { took(taken.snapshot, at: taken.date) }
      if let shown, delegate != nil {
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          self.delegate?.session(self, show: shown)
        }
      }
    }
  #endif

  // MARK: Telling the window

  private func publish(_ status: Status) {
    guard status != lastStatus else { return }
    lastStatus = status
    lock.locked {
      currentStatus = status
      pictureLog.add(status.note)
    }
    guard delegate != nil else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.delegate?.session(self, status: status)
    }
  }

  /// Clicks stop reaching the analyzer at once (the full status follows).
  private func publishControllable(_ controllable: Bool) {
    guard var status = lastStatus, status.controllable != controllable else { return }
    status.controllable = controllable
    status.tunable = status.tunable && controllable
    publish(status)
  }

  private func publishFrame() {
    dirty = false
    lastFrame = Date()
    guard delegate != nil, let image = screen?.image() else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.delegate?.session(self, show: image)
    }
  }

  private func pause(_ seconds: TimeInterval) {
    let deadline = Date() + seconds
    while Date() < deadline, !isStopping { Thread.sleep(forTimeInterval: 0.05) }
  }
}

/// In debug builds, a read of the live screen that comes 0.1 s or more late with the stream waiting (16 KB or more),
/// or parsing that takes 0.1 s or more, is a line in the Mac's log: how much of it the reading thread ran (its own CPU
/// time) and its base and current priority. Run little, it was held off the CPU (App Nap, busy loops); run much, its
/// own work was the cost. Release builds do nothing.
final class GapWatch {
  #if DEBUG
    private let began = Date()
    private let cpu = GapWatch.thread().cpu
    private var readEnded = Date()
    private var readCPU = 0.0
    private var bytes = 0
    private var drawing = false
    private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "live console")

    func read(_ count: Int, drawing: Bool) {
      readEnded = Date()
      readCPU = GapWatch.thread().cpu
      bytes = count
      self.drawing = drawing
      let took = readEnded.timeIntervalSince(began)
      guard took >= 0.1, count >= 16 << 10 else { return }
      let state = GapWatch.thread()
      Self.log.notice(
        "gap: a read of \(count) bytes came \(took, format: .fixed(precision: 3)) s after it was asked, the stream waiting; the reading thread ran \(self.readCPU - self.cpu, format: .fixed(precision: 3)) s of it, priority \(state.base)/\(state.current)\(drawing ? ", in a drawing" : "", privacy: .public)"
      )
    }

    func parsed() {
      let took = Date().timeIntervalSince(readEnded)
      guard took >= 0.1 else { return }
      let state = GapWatch.thread()
      Self.log.notice(
        "gap: parsing \(self.bytes) bytes took \(took, format: .fixed(precision: 3)) s; the reading thread ran \(state.cpu - self.readCPU, format: .fixed(precision: 3)) s of it, priority \(state.base)/\(state.current)\(self.drawing ? ", in a drawing" : "", privacy: .public)"
      )
    }

    /// The calling thread's CPU time so far (seconds), and its base and current priority.
    static func thread() -> (cpu: Double, base: Int32, current: Int32) {
      var info = thread_extended_info_data_t()
      var count = mach_msg_type_number_t(MemoryLayout<thread_extended_info_data_t>.size / MemoryLayout<natural_t>.size)
      let port = mach_thread_self()
      defer { mach_port_deallocate(mach_task_self_, port) }
      let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          thread_info(port, thread_flavor_t(THREAD_EXTENDED_INFO), $0, &count)
        }
      }
      guard result == KERN_SUCCESS else { return (0, 0, 0) }
      return (Double(info.pth_user_time + info.pth_system_time) / 1e9, info.pth_priority, info.pth_curpri)
    }
  #else
    func read(_ count: Int, drawing: Bool) {}
    func parsed() {}
  #endif
}

extension NSLock {
  /// `body` with the lock held (NSLock's own `withLock` needs macOS 14).
  func locked<T>(_ body: () throws -> T) rethrows -> T {
    lock()
    defer { unlock() }
    return try body()
  }
}
