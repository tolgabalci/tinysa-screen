import Foundation
import os

/// Keeps the tinySA's reference level where its AUTO raised it, for a while after a strong signal.
///
/// On AUTO (LEVEL › REF LEVEL › AUTO) firmware v1.4-333 raises the reference level a division as soon as any trace comes
/// within half a division of the graph's top, and lowers it again as soon as the traces are a division and a half under
/// the top (sa_core.c, after each sweep). Both happen at about the same level and with no wait, so a signal that comes
/// and goes (a reader's bursts, a key fob) moves the whole graph up and down, the waterfall's colours with it. AUTO is
/// only on or off, so the hold sets the level AUTO chose by hand (`trace reflevel 20`, the panel's label turning green)
/// and does AUTO's job meanwhile: a division up for a signal near the top, and AUTO back on (`trace reflevel auto`) once
/// nothing has come within a division and a half of the top for the hold's time, and no recording is running.
///
/// It never touches a level someone else set by hand, holds only a rise (AUTO lowering the level on its own is left
/// alone), and ends when the level changes another way: AUTO back on, another level set, another span.
public final class ReferenceHold: @unchecked Sendable {
  /// What a picture of the graph shows.
  public struct Look: Equatable, Sendable {
    /// The level at the graph's top line (the reference level), and the levels a division spans (positive).
    public var top: Double
    public var division: Double
    /// The reference level on AUTO (its label white) or set by hand (green).
    public var auto: Bool
    /// The live trace's highest level; nil when it isn't drawn.
    public var highest: Double?
    /// The span the graph shows, in hertz.
    public var start: Int64
    public var stop: Int64

    public init(top: Double, division: Double, auto: Bool, highest: Double?, start: Int64, stop: Int64) {
      self.top = top
      self.division = division
      self.auto = auto
      self.highest = highest
      self.start = start
      self.stop = stop
    }
  }

  /// A command for the analyzer.
  public enum Action: Equatable, Sendable {
    /// The reference level set by hand.
    case hold(Double)
    /// AUTO back on.
    case auto

    public var command: String {
      switch self {
      case .hold(let level): return "trace reflevel \(ReferenceHold.text(level))"
      case .auto: return "trace reflevel auto"
      }
    }
  }

  /// What a picture led to: a command to send, and what to say in the log.
  public struct Outcome: Equatable, Sendable {
    public var action: Action?
    public var note: String?

    public init(action: Action? = nil, note: String? = nil) {
      self.action = action
      self.note = note
    }
  }

  /// The decisions, from what the pictures show and when: no analyzer and no clock of its own, so tests drive it.
  public struct Rules: Equatable, Sendable {
    /// The level held (set by hand by the hold); nil when none is.
    public private(set) var held: Double?
    /// When a level within a division and a half of the top last showed while holding.
    public private(set) var strongAt: Date?
    /// The span the hold began under; nil after `resume` until a picture shows it.
    private var heldSpan: ClosedRange<Int64>?
    /// A command sent, not on the screen yet, and when it went.
    private var pending: Action?
    private var pendingAt: Date?
    /// The top shown last on AUTO, and the span then: a higher top under the same span is AUTO's rise.
    private var autoTop: Double?
    private var lastSpan: ClosedRange<Int64>?
    /// Waiting for a recording to end before AUTO goes back on (said once).
    private var waitingForRecording = false

    /// How long a command may take to show on the screen before the screen is believed instead.
    public static let patience: TimeInterval = 5
    /// Up a division when the live trace comes within half a division of the top, and held while within one and a
    /// half: AUTO's own margins.
    public static let raiseWithin = 0.5
    public static let keepWithin = 1.5
    /// Levels closer than this are the same (the labels read to a tenth of a decibel or better).
    public static let tolerance = 0.1

    public init() {}

    /// Holding `level` from before (the app quit without letting go, a crash say): kept on if a picture shows it still
    /// set by hand, its time counted from `time`.
    public mutating func resume(_ level: Double, at time: Date) {
      held = level
      strongAt = time
      heldSpan = nil
      pending = nil
      pendingAt = nil
    }

    /// A picture's look at `time`. `seconds`: how long the hold lasts after the last strong signal (nil or 0: off);
    /// `recording`: a recording running (AUTO isn't put back on until it ends); `mayAct`: commands can go to the
    /// analyzer now (a tinySA on USB, its picture coming), else a hold waits; `taken`: a program's session set the
    /// reference level itself, and has it until it ends.
    public mutating func step(
      _ look: Look, at time: Date, holdFor seconds: TimeInterval?, recording: Bool, mayAct: Bool, taken: Bool = false
    ) -> Outcome {
      let span = look.start...look.stop
      // A command on its way: the screen is believed once it shows it, or once it has had time to.
      if let action = pending {
        let shows: Bool
        switch action {
        case .hold(let level): shows = !look.auto && abs(look.top - level) < Self.tolerance
        case .auto: shows = look.auto
        }
        if !shows, let at = pendingAt, time.timeIntervalSince(at) < Self.patience { return Outcome() }
        pending = nil
        pendingAt = nil
        if !shows, case .hold(let level) = action, held != nil {
          endHold(look, span)
          return Outcome(note: "\(ReferenceHold.text(level)) dBm didn't show on the tinySA: hold given up")
        }
      }
      if let level = held {
        if heldSpan == nil { heldSpan = span }  // resumed: the span it shows now
        // Changed another way (the tinySA's menu, a program, the tinySA restarted): the level stays as it is now.
        if look.auto || abs(look.top - level) >= Self.tolerance {
          let why = look.auto ? "AUTO is back on" : "Another level was set by hand"
          endHold(look, span)
          return Outcome(note: "\(why): \(ReferenceHold.text(level)) dBm no longer held")
        }
        if taken {
          endHold(look, span)
          return Outcome(note: "A program set the reference level itself: \(ReferenceHold.text(level)) dBm left to it")
        }
        guard mayAct else { return Outcome() }  // nothing sent until commands can go again
        // Another span (a band chosen): the level held was for the last one's signals, so AUTO picks one for this.
        if span != heldSpan { return release(look, span, at: time, why: "Another span") }
        guard let seconds, seconds > 0 else {
          return release(look, span, at: time, why: "The hold is off in Settings")
        }
        if let highest = look.highest {
          if highest > look.top - Self.raiseWithin * look.division {
            let raised = (look.top + look.division).rounded(toPlaces: 2)
            held = raised
            strongAt = time
            pending = .hold(raised)
            pendingAt = time
            return Outcome(
              action: .hold(raised),
              note: "A signal at \(ReferenceHold.text(highest)) dBm near the top: raised to \(ReferenceHold.text(raised)) dBm and held")
          }
          if highest >= look.top - Self.keepWithin * look.division { strongAt = time }
        }
        guard let strongAt, time.timeIntervalSince(strongAt) >= seconds else {
          waitingForRecording = false
          return Outcome()
        }
        guard !recording else {
          defer { waitingForRecording = true }
          return waitingForRecording
            ? Outcome() : Outcome(note: "Quiet for \(ReferenceHold.text(seconds)) s: AUTO back on once the recording ends")
        }
        return release(look, span, at: time, why: "Quiet for \(ReferenceHold.text(seconds)) s")
      }
      // Not holding: AUTO's rise (a higher top on AUTO, under the same span) is held there.
      let before = autoTop
      let sameSpan = lastSpan == span
      autoTop = look.auto ? look.top : nil
      lastSpan = span
      guard look.auto, sameSpan, let before, look.top >= before + Self.tolerance, let seconds, seconds > 0, mayAct,
        !taken
      else {
        return Outcome()
      }
      held = look.top
      heldSpan = span
      strongAt = time
      pending = .hold(look.top)
      pendingAt = time
      return Outcome(
        action: .hold(look.top),
        note: "AUTO raised the reference level from \(ReferenceHold.text(before)) to \(ReferenceHold.text(look.top)) dBm: held there")
    }

    /// The hold ended without a command: the level stays as the screen shows it.
    private mutating func endHold(_ look: Look, _ span: ClosedRange<Int64>) {
      held = nil
      strongAt = nil
      heldSpan = nil
      waitingForRecording = false
      autoTop = look.auto ? look.top : nil
      lastSpan = span
    }

    /// AUTO back on: it picks the level from the next sweep (a fall then isn't a rise to hold).
    private mutating func release(_ look: Look, _ span: ClosedRange<Int64>, at time: Date, why: String) -> Outcome {
      let level = held
      endHold(look, span)
      autoTop = nil
      pending = .auto
      pendingAt = time
      return Outcome(action: .auto, note: "\(why): AUTO back on (\(level.map(ReferenceHold.text) ?? "?") dBm was held)")
    }

    /// Let go of without a command (the analyzer gone, or AUTO sent as the app let go of it).
    public mutating func forget() { self = Rules() }
  }

  /// How long the hold lasts after the last strong signal; nil or 0 for off. Asked at each picture.
  public var holdSeconds: @Sendable () -> TimeInterval? = { nil }
  /// Whether a recording is running (the window's or a program's): AUTO isn't put back on until none is.
  public var recording: @Sendable () -> Bool = { false }
  /// Whether commands can go to the analyzer now: a tinySA on USB, its picture coming.
  public var mayAct: @Sendable () -> Bool = { false }
  /// Whether a program's session set the reference level itself: it has it until the session ends.
  public var taken: @Sendable () -> Bool = { false }
  /// Sends commands to the analyzer; `done(true)` once it took them.
  public var send: (@Sendable (_ commands: [String], _ done: @escaping @Sendable (Bool) -> Void) -> Void)?
  /// The level held now (nil: none), each time it changes.
  public var onChange: (@Sendable (Double?) -> Void)?

  private let lock = NSLock()
  private var rules = Rules()
  /// The labels read for each fingerprint (`Graph.labelPrint`), and whether a read is under way.
  private var scales: [Int: GraphScale] = [:]
  private var reading = false
  private let readingQueue = DispatchQueue(label: "tinySA Screen reference hold labels", qos: .utility)

  static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "reference hold")

  public init() {}

  /// The level held now; nil when none is.
  public var held: Double? { lock.locked { rules.held } }

  /// When AUTO goes back on if nothing strong comes meanwhile (a recording running puts it later); nil when nothing is
  /// held.
  public func autoAt(holdFor seconds: TimeInterval?) -> Date? {
    lock.locked {
      guard rules.held != nil, let strongAt = rules.strongAt, let seconds, seconds > 0 else { return nil }
      return strongAt.addingTimeInterval(seconds)
    }
  }

  /// Picks up a hold from before the app last quit (a crash, say): `level` is kept on if the tinySA still shows it set
  /// by hand, and AUTO goes back on as usual.
  public func resume(_ level: Double) {
    lock.locked { rules.resume(level, at: Date()) }
    Self.log.notice("Holding \(ReferenceHold.text(level), privacy: .public) dBm from before, if the tinySA still shows it")
  }

  /// A frame: what it shows of the graph is judged, and a command sent when one is due. Frames with something over the
  /// graph, or labels not read yet, are passed over.
  public func seen(_ screen: Snapshot, at time: Date) {
    guard ScreenState.of(screen) == .graph, let graph = Graph.find(on: screen), graph.gridRows.count > 1,
      let manual = AnalyzerSetup.manualReference(on: screen),
      let scale = scale(for: graph.labelPrint(on: screen), graph: graph, screen: screen)
    else { return }
    // The live trace's highest point matters only while holding.
    let holding = lock.locked { rules.held != nil }
    guard let look = Self.look(on: screen, graph: graph, scale: scale, manual: manual, highest: holding) else { return }
    let (seconds, recording, mayAct, taken) = (holdSeconds(), self.recording(), self.mayAct(), self.taken())
    let (outcome, held, changed) = lock.locked { () -> (Outcome, Double?, Bool) in
      let before = rules.held
      let outcome = rules.step(look, at: time, holdFor: seconds, recording: recording, mayAct: mayAct, taken: taken)
      return (outcome, rules.held, rules.held != before)
    }
    if let note = outcome.note { Self.log.notice("\(note, privacy: .public)") }
    if changed { onChange?(held) }
    guard let action = outcome.action, let send else { return }
    send([action.command]) { [weak self] took in
      guard !took, let self else { return }
      Self.log.notice("\(action.command, privacy: .public) didn't reach the tinySA: hold let go of")
      let had = self.lock.locked { () -> Bool in
        defer { self.rules.forget() }
        return self.rules.held != nil
      }
      if had { self.onChange?(nil) }
    }
  }

  /// What a picture shows, from its graph, its labels as read and its reference level's colour (`manual`: set by
  /// hand); with `highest`, the live trace's highest level too. Nil when the grid's divisions can't be told.
  public static func look(on screen: Snapshot, graph: Graph, scale: GraphScale, manual: Bool, highest: Bool) -> Look? {
    guard graph.gridRows.count > 1 else { return nil }
    let division = -scale.perRow * Double(graph.gridRows[1] - graph.gridRows[0])
    guard division > 0 else { return nil }
    let top = highest ? graph.traceRows(on: screen).compactMap { $0 }.min() : nil
    return Look(
      top: scale.level(atRow: Double(graph.top)).rounded(toPlaces: 2), division: division.rounded(toPlaces: 2),
      auto: !manual, highest: highest ? top.map { scale.level(atRow: Double($0)).rounded(toPlaces: 1) } : nil,
      start: scale.start, stop: scale.stop)
  }

  /// The app is letting go of the analyzer (quitting, lending it to another program, the analyzer gone), with `send`
  /// to its console: AUTO back on when a level is held, so the analyzer is left as it would be without the app. When
  /// AUTO doesn't go (the analyzer unplugged), the level stays held, to be picked up when the analyzer is back (the
  /// pictures then tell whether it still shows it).
  public func lettingGo(_ send: (String) -> Bool) {
    guard let held = lock.locked({ rules.held }) else { return }
    guard send(Action.auto.command) else {
      Self.log.notice(
        "Letting go of the tinySA: AUTO couldn't be put back on, \(ReferenceHold.text(held), privacy: .public) dBm still held")
      return
    }
    lock.locked { rules.forget() }
    Self.log.notice("Letting go of the tinySA: AUTO back on (\(ReferenceHold.text(held), privacy: .public) dBm was held)")
    onChange?(nil)
  }

  /// The labels for `print`: read before (by this process, or another, on disk), or read now on a queue of their own,
  /// nil meanwhile.
  private func scale(for print: Int, graph: Graph, screen: Snapshot) -> GraphScale? {
    let known = lock.locked { () -> GraphScale? in
      if let scale = scales[print] { return scale }
      if LabelCache.enabled, let scale = LabelCache.shared.scale(for: print) {
        scales[print] = scale
        return scale
      }
      return nil
    }
    if let known { return known }
    let start = lock.locked { () -> Bool in
      guard !reading else { return false }
      reading = true
      return true
    }
    guard start else { return nil }
    readingQueue.async { [weak self] in
      let scale = GraphScale.read(graph, on: screen)
      guard let self else { return }
      self.lock.locked {
        self.reading = false
        guard let scale else { return }
        if self.scales.count > 32 { self.scales.removeAll() }
        self.scales[print] = scale
      }
      if let scale, LabelCache.enabled { LabelCache.shared.store(scale, for: print) }
    }
    return nil
  }

  /// A level for a command and the log: "20", "-12.5".
  public static func text(_ value: Double) -> String {
    let rounded = value.rounded(toPlaces: 2)
    if rounded == rounded.rounded() { return String(Int(rounded)) }
    return String(format: "%.2f", rounded).replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
  }
}

extension Double {
  /// Rounded to `places` decimal places.
  fileprivate func rounded(toPlaces places: Int) -> Double {
    let scale = pow(10, Double(places))
    return (self * scale).rounded() / scale
  }
}
