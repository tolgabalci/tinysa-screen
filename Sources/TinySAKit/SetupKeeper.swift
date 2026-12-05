import Foundation
import os

/// The analyzer's set-up (`AnalyzerSetup`): read from its console and its screen, and put as recommended on request
/// (Reset, a program's work) or as it's found (Trace 1). What it last read is kept, followed from the commands sent
/// through tinySA Screen since, and read again once it may have changed another way (the analyzer's own menu used, a
/// new connection). Its work waits for the analyzer: not on the main thread.
public final class SetupKeeper: @unchecked Sendable {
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
  /// When the latest read was made: the session's own span, set or read after it, is newer.
  private var readAt = Date.distantPast
  /// One set-up at a time: a program's and Reset's, say.
  private let working = NSLock()
  /// Trace 1 frozen or not, told from the window's pictures; its own lock, as each picture is looked at under it.
  private var watch = FreezeWatch()
  private let watchLock = NSLock()

  /// Told of each change of what's known, on the thread it changed on.
  public var onChange: ((AnalyzerSetup.State) -> Void)?
  /// Told when commands changed the set-up in a way not followed from them: it's worth reading again.
  public var onMayHaveChanged: (() -> Void)?

  /// Its reads and set-ups, in the Mac's log (category "setup").
  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "setup")

  public init(session: Session) {
    self.session = session
  }

  /// What was last read, followed since.
  public var state: AnalyzerSetup.State { lock.locked { current } }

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
        current = state
        self.stale = stale
      }
    }
  #endif

  /// The analyzer is gone: nothing is known of it.
  public func forget() {
    watchLock.locked { watch.reset() }
    let changed = lock.locked { () -> Bool in
      stale = true
      readFailed = nil  // another analyzer, or the same one again: asked afresh
      defer { current = AnalyzerSetup.State() }
      return current != AnalyzerSetup.State()
    }
    if changed { onChange?(AnalyzerSetup.State()) }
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

  /// Commands that went to the analyzer (the app's own, `ours`, or a program's): what each is known to do followed
  /// (traces shown and their calculations, markers on and off, a span set, the app's own SUBTRACT undone), and the
  /// set-up read again before it's relied on when one changed it another way (MEASURE, a menu pressed, a program's
  /// SUBTRACT).
  public func followed(_ commands: [String], ours: Bool = false) {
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
    let changed = lock.locked { () -> AnalyzerSetup.State? in
      generation += 1
      if known.contains(where: { $0.lowercased().hasPrefix("trace 1 subtract") }) { subtractToggled = Date() }
      if unfollowed { stale = true }
      guard current.traces != nil else { return nil }
      let after = AnalyzerSetup.assuming(current, after: known)
      if let span = after.span, after.zeroSpan == false { lastSpan = span }
      guard after != current else { return nil }
      current = after
      return current
    }
    if let changed { onChange?(changed) }
    if unfollowed { onMayHaveChanged?() }
  }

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
  /// waiting for it up to `wait` seconds; else one captured now. Nil when the analyzer didn't answer.
  @discardableResult
  public func read(pictureSince since: Date = .distantPast, nth: Int = 1, wait: TimeInterval = 3) -> AnalyzerSetup.State? {
    // Commands followed while it read: what they left is newer than the read, so it reads once more (a set-up then
    // goes by what they left, not by what was before them).
    guard let first = readOnce(pictureSince: since, nth: nth, wait: wait) else { return nil }
    guard first.discarded else { return first.state }
    return readOnce(pictureSince: Date(), nth: 1, wait: wait)?.state
  }

  /// The set-up read the way programs' reads go (`Session.console`): over the live screen each command is sent as a
  /// sweep's drawing begins, so none cuts a sweep short (`read` pauses the live screen and sends them as they come). A
  /// sweep a command, so slower: for the command line alone, before a program's session does its work.
  public func readBetweenSweeps() -> AnalyzerSetup.State? {
    guard !keypadShown else { return nil }  // refused, or held until it closes: read once its program has closed it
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
    guard let first = readOnce(pictureSince: .distantPast, nth: 1, wait: 3, via: via) else { return nil }
    guard first.discarded else { return first.state }
    return readOnce(pictureSince: Date(), nth: 1, wait: 3, via: via)?.state  // commands came meanwhile: once more
  }

  /// A keypad open on the analyzer's latest picture: a read would be refused (a program's commands) or held until it
  /// closes (the set-up's own), so a program's session isn't set up by reading meanwhile; once its program closes it, it
  /// is.
  var keypadShown: Bool {
    session.recorder.latestSnapshot().map { ScreenState.of($0.snapshot).isKeypad } ?? false
  }

  /// A read got no answer in the last minute: a program's session isn't set up by reading meanwhile (each try would
  /// cut a sweep of its work).
  public var readFailedLately: Bool { lock.locked { readFailed.map { Date().timeIntervalSince($0) < 60 } ?? false } }

  private func readOnce(
    pictureSince since: Date, nth: Int, wait: TimeInterval,
    via: (([String]) -> Result<[String], AnalyzerError>)? = nil
  ) -> (state: AnalyzerSetup.State, discarded: Bool)? {
    let began = (time: Date(), generation: lock.locked { generation })
    let asked = via.map { $0(AnalyzerSetup.read) } ?? send(AnalyzerSetup.read)
    guard case .success(let replies) = asked, var state = AnalyzerSetup.state(from: replies) else {
      // No answer (not a keypad's refusal, which its program can close): a program's set-ups don't read again for a
      // minute, each try cutting a sweep of its work.
      let refused = (try? asked.get())?.contains { $0.lowercased().contains("keypad active") } == true
      if !refused { lock.locked { readFailed = Date() } }
      Self.log.notice("setup read: \(refused ? "a keypad is open" : "no answer", privacy: .public)")
      return nil
    }
    // Paused, the analyzer draws nothing new: its latest picture as it is.
    let frozen = state.paused == true
    if let screen = picture(since: frozen ? .distantPast : since, nth: nth, wait: frozen ? 0 : wait) {
      state.panel = AnalyzerSetup.panel(on: screen)
      state.waterfall = Waterfall.on(screen)
    }
    // SUBTRACT toggled a moment ago: a "Norm." still there is the panel not drawn again yet (toggling on it again
    // would turn it back on).
    if state.panel?.subtract == true, let toggled = lock.locked({ subtractToggled }), Date().timeIntervalSince(toggled) < 10
    {
      state.panel?.subtract = false
    }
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
      state.referenceHeld = current.referenceHeld  // the app's own hold, not the analyzer's to tell
      if let span = AnalyzerSetup.spanSeen(state) { lastSpan = span }
      readAt = began.time
      defer {
        current = state
        stale = false
        readFailed = nil
      }
      return current != state
    }
    guard let changed = kept else {
      Self.log.notice("setup read: commands came while it read; read again")
      return (state, true)
    }
    if changed { onChange?(state) }
    let differences = AnalyzerSetup.differences(state, items: Set(AnalyzerSetup.Item.allCases)).map(\.now)
    Self.log.notice(
      "setup read: \(differences.isEmpty ? "as recommended" : differences.joined(separator: "; "), privacy: .public)")
    return (state, false)
  }

  /// What `setUp` did: the items put right (as each was before), those it couldn't, and why it couldn't start.
  public struct Outcome: Sendable, Equatable {
    public var fixed: [AnalyzerSetup.Difference] = []
    public var left: [AnalyzerSetup.Difference] = []
    public var failure: String?
    /// MULTI BAND left on because its button isn't pressed on the analyzer's firmware
    /// (`AnalyzerSetup.pressesMultiBand`): what `left` says of it, for a band chosen meanwhile, which has no effect.
    public var multiBandLeftOn: String?

    public init(fixed: [AnalyzerSetup.Difference] = [], left: [AnalyzerSetup.Difference] = [], failure: String? = nil) {
      self.fixed = fixed
      self.left = left
      self.failure = failure
    }
  }

  /// The set-up put as recommended for `items` (Trace 1 always), only what differs: read first unless what's known is
  /// fresh (`fresh` asks for a read all the same), then the console's commands, the waterfall pressed on, and read
  /// again to see what took. `kept`: the trace the analyzer's own markers hold their peaks on, left alone;
  /// `ownMarkers`: those markers are the Peaks menu's choice, so markers on are as they should be. `unfreeze`: Trace
  /// 1 unfrozen even when it looks live (a frozen trace can't be read). `mayRead` false: from what's known alone,
  /// nothing read and the waterfall not pressed (a program's session at work, whose sweeps a read would cut).
  public func setUp(
    _ items: Set<AnalyzerSetup.Item>, ownMarkers: Bool = false, keeping kept: Int? = nil, fresh: Bool = false,
    unfreeze: Bool = false, mayRead: Bool = true
  ) -> Outcome {
    working.lock()
    defer { working.unlock() }
    let known = state
    // Nothing known yet: read once all the same (a program's first request, the command line alone), but no more: the
    // waterfall's presses, the span and the read after still wait while a program's session is at work.
    // One that didn't answer isn't asked again in a session for a minute: each try cuts a sweep of the program's work.
    let readFirst = mayRead || (known.traces == nil && !readFailedLately && !keypadShown)
    let wanted = readFirst && (fresh || isStale || known.traces == nil)
    guard var state = wanted ? read() : known else {
      return Outcome(failure: "The tinySA didn't answer.")
    }
    state = withSessionSpan(state)
    // From what's known alone, nothing that redraws all of the screen or sets its span: not the waterfall's presses,
    // the spectrum analyzer's defaults, nor a span in place of zero span.
    let allowed = mayRead ? items : items.subtracting([.waterfall, .analyzer, .span, .multiBand])
    var differences = AnalyzerSetup.differences(state, items: allowed, keeping: kept, ownMarkers: ownMarkers)
    let before = differences
    // The signal generator first: leaving it sets the analyzer's defaults, so it's read again after.
    if differences.contains(where: { $0.item == .analyzer }) {
      if case .failure(let error) = send(["mode input"]) { return failed(error, left: before) }
      Thread.sleep(forTimeInterval: 1)
      guard let after = read(pictureSince: Date(), wait: 4) else {
        mayHaveChanged()  // the signal generator left (or not): read again before it's relied on
        return Outcome(left: before, failure: "The tinySA didn't answer.")
      }
      state = after
      differences = AnalyzerSetup.differences(state, items: items, keeping: kept, ownMarkers: ownMarkers)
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
      firmware: firmware)
    if unfreeze, !commands.contains("trace 1 freeze off") { commands.insert("trace 1 freeze off", at: 0) }
    let sent = Date()
    Self.log.notice(
      "setup: \(items.map(\.rawValue).sorted().joined(separator: " "), privacy: .public): sending \(commands.joined(separator: "; "), privacy: .public)\(differences.contains { $0.item == .waterfall } ? " and the waterfall" : "", privacy: .public)")
    if !commands.isEmpty {
      if case .failure(let error) = send(commands) { return failed(error, left: before) }
      followed(commands, ours: true)  // what they did, known without reading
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
        AnalyzerSetup.assuming(state, after: commands), items: allowed, keeping: kept, ownMarkers: ownMarkers)
      let leftItems = Set(left.map(\.item))
      return Outcome(fixed: before.filter { !leftItems.contains($0.item) }, left: left)
    }
    // A whole sweep drawn after the commands: the panel (MEASURE, PAUSED) is drawn again only then. Paused or a
    // trigger waiting, and left so, the analyzer draws nothing new: its latest picture as it is.
    let still =
      (state.paused == true || state.panel?.paused == true || state.panel?.armed == true)
      && !commands.contains("trigger auto")
    var after =
      read(pictureSince: still ? .distantPast : sent.addingTimeInterval(0.2), nth: still ? 1 : 2, wait: still ? 0 : 8)
      ?? state
    var left = AnalyzerSetup.differences(after, items: items, keeping: kept, ownMarkers: ownMarkers)
    // Something not put right yet: the tinySA may not have drawn its panel again. Once more, a moment later.
    if !left.isEmpty, !commands.isEmpty, !still {
      Thread.sleep(forTimeInterval: 1.5)
      after = read(pictureSince: Date(), nth: 1, wait: 4) ?? after
      left = AnalyzerSetup.differences(after, items: items, keeping: kept, ownMarkers: ownMarkers)
    }
    let leftItems = Set(left.map(\.item))
    var outcome = Outcome(fixed: before.filter { !leftItems.contains($0.item) }, left: left)
    if multiBandOn, leftItems.contains(.multiBand), !AnalyzerSetup.pressesMultiBand(firmware: firmware) {
      outcome.left = AnalyzerSetup.explaining(left, notPressedOn: firmware)
      outcome.multiBandLeftOn = AnalyzerSetup.multiBandLeftOn(firmware: firmware)
    }
    return outcome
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

  /// Commands sent with the live screen paused for a moment, waited for; taken back if they haven't started within
  /// 30 s (they never go later, unasked).
  private func send(_ commands: [String]) -> Result<[String], AnalyzerError> {
    session.send(commands, timeout: 30)
  }

  /// The `nth` picture drawn at `since` or later: the live screen's, waited for up to `wait` seconds; else one
  /// captured now (the command line alone, no live screen; a paused analyzer), else the latest.
  private func picture(since: Date, nth: Int = 1, wait: TimeInterval) -> Snapshot? {
    // No live screen (the command line alone, or a session's hold with it off): the latest, or one captured now.
    let deadline = Date().addingTimeInterval(session.recorder.latestSnapshot() == nil || !session.live ? 0 : wait)
    var seen: [Date] = []
    while true {
      if let latest = session.recorder.latestSnapshot(), latest.time >= since {
        if !seen.contains(latest.time) { seen.append(latest.time) }
        if seen.count >= nth { return latest.snapshot }
      }
      if Date() >= deadline { break }
      Thread.sleep(forTimeInterval: 0.05)
    }
    if case .success(let screen)? = session.screenNow(timeout: 10) { return screen }
    return session.recorder.latestSnapshot()?.snapshot
  }
}
